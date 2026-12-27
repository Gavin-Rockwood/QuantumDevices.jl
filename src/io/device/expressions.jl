# The wire format belongs to QuantumDevices, independently of SQT's internal AST.
const _IO_EXPRESSION_OPERATIONS = Dict(string(f) => f for f in (+, -, *, /, ^, conj, real, imag, abs, abs2, sqrt, exp, log, sin, cos, tan, sinpi, cospi, sinh, cosh, asin, acos, atan))

function _encode_expression(expression::DeviceExpr, writer, path)
    isnothing(expression.algebra) ||
        _ioerror(path, "algebra-bound expressions are not portable without a captured algebra declaration; restore physical declarations before saving")
    node = expression_node(expression)
    kind = first(node)
    record = Dict{String,Any}("tag" => "device_expression", "version" => 1, "kind" => string(kind))
    if kind == :val
        record["value"] = _encode_record(node[2], writer, "$path/value")
    elseif kind == :op
        record["reference"] = _encode_record(node[2], writer, "$path/reference")
    elseif kind == :identity
        record["owner"] = string(node[2])
    elseif kind == :adjoint
        record["argument"] = _encode_expression(node[2], writer, "$path/argument")
    elseif kind == :power
        record["argument"] = _encode_expression(node[2], writer, "$path/argument")
        record["exponent"] = _encode_record(node[3], writer, "$path/exponent")
    elseif kind == :call
        operation = node[2]
        id = string(operation)
        get(_IO_EXPRESSION_OPERATIONS, id, nothing) === operation ||
            _ioerror(path, "unsupported native expression operation $id")
        record["operation"] = id
        record["arguments"] = [_encode_expression(argument, writer, "$path/arguments/$i")
                               for (i, argument) in enumerate(node[3:end])]
    else
        _ioerror(path, "unsupported native expression node $kind")
    end
    return record
end

function _expression_record_fields(record, required, path)
    Set(keys(record)) == Set(("tag", "version", "kind", required...)) ||
        _ioerror(path, "invalid native expression fields")
    get(record, "version", nothing) == 1 || _ioerror(path, "unsupported native expression version")
end

function _expression_atom(reference, path)
    reference isa OperatorRef && return op(reference.owner, reference.name)
    reference isa BoundOperatorRef && return bound_operator(reference)
    return _ioerror(path, "expression atom requires a physical or scoped operator reference")
end

function _decode_expression(record, reader, path)
    kind = get(record, "kind", nothing)
    if kind == "val"
        _expression_record_fields(record, ("value",), path)
        value = _decode_record(record["value"], reader, "$path/value")
        value isa Number || _ioerror(path, "expression scalar must be a number")
        return val(value)
    elseif kind == "op"
        _expression_record_fields(record, ("reference",), path)
        return _expression_atom(_decode_record(record["reference"], reader, "$path/reference"), path)
    elseif kind == "identity"
        _expression_record_fields(record, ("owner",), path)
        record["owner"] isa String || _ioerror(path, "identity owner must be a string")
        return operator_identity(Symbol(record["owner"]))
    elseif kind == "adjoint"
        _expression_record_fields(record, ("argument",), path)
        argument = _decode_record(record["argument"], reader, "$path/argument")
        argument isa DeviceExpr || _ioerror(path, "adjoint argument must be a native expression")
        return adjoint(argument; auto = false)
    elseif kind == "power"
        _expression_record_fields(record, ("argument", "exponent"), path)
        argument = _decode_record(record["argument"], reader, "$path/argument")
        argument isa DeviceExpr || _ioerror(path, "power argument must be a native expression")
        exponent = _decode_record(record["exponent"], reader, "$path/exponent")
        exponent isa Integer && !(exponent isa Bool) && exponent >= 0 ||
            _ioerror(path, "operator power must be a nonnegative integer")
        return argument^exponent
    elseif kind == "call"
        _expression_record_fields(record, ("operation", "arguments"), path)
        operation = get(_IO_EXPRESSION_OPERATIONS, record["operation"], nothing)
        isnothing(operation) && _ioerror(path, "unknown native expression operation")
        record["arguments"] isa AbstractVector || _ioerror(path, "expression arguments must be a list")
        arguments = [_decode_record(argument, reader, "$path/arguments/$i")
                     for (i, argument) in enumerate(record["arguments"])]
        all(argument -> argument isa DeviceExpr, arguments) || _ioerror(path, "invalid expression argument")
        return _restore_expression_call(operation, arguments, path)
    end
    return _ioerror(path, "unknown native expression node")
end

function _expression_scalar(expression::DeviceExpr)
    node = expression_node(expression)
    return node[1] == :val ? node[2] : nothing
end

# Historical scalar shifts meant the identity on the expression's full support.
function _restore_expression_call(operation, arguments, path; legacy = false)
    count = length(arguments)
    valid_arity = operation in (+, *) ? count >= 1 : operation in (-, atan) ? count in (1, 2) :
        operation in (/, ^) ? count == 2 : count == 1
    valid_arity || _ioerror(path, "invalid arity for expression operation $(string(operation))")
    values = [_expression_scalar(argument) for argument in arguments]
    if legacy && all(!isnothing, values)
        return val(operation(values...))
    end
    if legacy && operation in (+, -)
        owners = sort!(collect(union((expression_owners(argument) for argument in arguments)...)); by = string)
        isempty(owners) && _ioerror(path, "operator scalar shift has no declared support")
        unit = reduce(*, operator_identity.(owners))
        arguments = [isnothing(value) ? argument : value*unit for (argument, value) in zip(arguments, values)]
    elseif operation === (/)
        length(arguments) == 2 && !isnothing(values[2]) ||
            _ioerror(path, "only scalar division is supported")
        return arguments[1]/values[2]
    end
    return operation(arguments...)
end

# Decode the verified historical tuple representation directly into native nodes.
function _decode_legacy_expression(record, reader, path)
    node = _decode_record(record, reader, "$path/legacy")
    node isa Tuple && !isempty(node) || _ioerror(path, "invalid legacy expression")
    kind = first(node)
    if kind == :val && length(node) == 2
        node[2] isa Number || _ioerror(path, "invalid legacy scalar")
        return val(node[2])
    elseif kind == :op && length(node) == 2
        return _expression_atom(node[2], path)
    elseif kind == :adjoint && length(node) == 2 && node[2] isa DeviceExpr
        return adjoint(node[2])
    elseif kind == :power && length(node) == 3 && node[2] isa DeviceExpr
        node[3] isa Integer && !(node[3] isa Bool) && node[3] >= 0 ||
            _ioerror(path, "invalid legacy operator power")
        return node[2]^node[3]
    elseif kind == :call && length(node) >= 3
        operation = node[2]
        get(_IO_EXPRESSION_OPERATIONS, string(operation), nothing) === operation ||
            _ioerror(path, "unsupported legacy expression operation")
        all(argument -> argument isa DeviceExpr, node[3:end]) || _ioerror(path, "invalid legacy expression arguments")
        return _restore_expression_call(operation, collect(node[3:end]), path; legacy = true)
    end
    return _ioerror(path, "invalid legacy expression node")
end
