const _IO_PROCEDURE_RELATIONS = Union{SQT.Property,SQT.Assumption,SQT.Equation,SQT.RewriteRule,SQT.Relations}

function _procedure_record(spec::NamedTuple, writer, path)
    spec = restore_recipe_procedure(spec)
    return Dict("tag" => "recipe_procedure", "version" => 1,
        "declaration" => spec.yaml, "mode" => string(spec.mode),
        "systems" => string.(collect(spec.systems)),
        "bindings" => _encode_record(spec.bindings, writer, "$path/bindings"),
        "assumptions" => _encode_record(spec.assumptions, writer, "$path/assumptions"),
        "producer" => _encode_record(procedure_environment(), writer, "$path/producer"))
end

function _procedure_relation_record(value::_IO_PROCEDURE_RELATIONS, writer, path)
    capture_procedure_value(value)
    fields = Dict(string(name) => _encode_record(getfield(value,name), writer, "$path/$name")
                  for name in fieldnames(typeof(value)))
    return Dict("tag" => "procedure_relation", "version" => 1, "kind" => string(nameof(typeof(value))), "fields" => fields)
end

function _restore_procedure_relation(record, reader, path)
    Set(keys(record)) == Set(("tag","version","kind","fields")) && record["version"] == 1 ||
        _ioerror(path, "unsupported procedure relation record")
    layouts = Dict("Property" => (:predicate,:parameters), "Assumption" => (:subject,:property),
        "Equation" => (:left,:right), "RewriteRule" => (:from,:to,:premises),
        "Relations" => (:assumptions,:equations,:rules))
    kind = record["kind"]
    haskey(layouts,kind) || _ioerror(path, "unknown procedure relation kind")
    fields = record["fields"]
    fields isa AbstractDict && Set(keys(fields)) == Set(string.(layouts[kind])) ||
        _ioerror(path, "invalid procedure relation fields")
    values = NamedTuple{layouts[kind]}(Tuple(_decode_record(fields[string(name)],reader,"$path/$name") for name in layouts[kind]))
    try
        if kind == "Property"
            values.predicate isa Symbol && values.parameters isa Tuple || _ioerror(path,"property requires a Symbol predicate and tuple parameters")
            return SQT.Property(values.predicate, values.parameters...)
        end
        kind == "Assumption" && return SQT.Assumption(values.subject, values.property)
        kind == "Equation" && return SQT.Equation(values.left, values.right)
        kind == "RewriteRule" && return SQT.RewriteRule(values.from, values.to; premises=values.premises)
        return SQT.Relations(; values...)
    catch error
        error isa InterruptException && rethrow()
        _ioerror(path, "invalid procedure relation: $(sprint(showerror,error))")
    end
end

function _restore_procedure(record, reader, path)
    expected = Set(("tag","version","declaration","mode","systems","bindings","assumptions","producer"))
    Set(keys(record)) == expected && record["version"] == 1 || _ioerror(path, "unsupported recipe procedure record")
    record["declaration"] isa String && record["mode"] isa String || _ioerror(path, "invalid procedure declaration or mode")
    record["systems"] isa AbstractVector && all(item -> item isa String, record["systems"]) ||
        _ioerror(path, "procedure systems must be an ordered string list")
    bindings = _decode_record(record["bindings"], reader, "$path/bindings")
    assumptions = _decode_record(record["assumptions"], reader, "$path/assumptions")
    producer = _decode_record(record["producer"], reader, "$path/producer")
    producer isa NamedTuple && all(name -> haskey(producer,name), (:symbolicquantumtheory,:expected_sqt_revision)) ||
        _ioerror(path, "procedure producer identity is missing")
    try
        # Parse defining data only: load_procedure may invoke captured bindings.
        return restore_recipe_procedure(record["declaration"], Tuple(Symbol.(record["systems"])),
            bindings, assumptions, Symbol(record["mode"]))
    catch error
        error isa InterruptException && rethrow()
        _ioerror(path, "invalid captured procedure: $(sprint(showerror,error))")
    end
end

# Provenance is inspected as data. Opening a model never reconstructs a callable
# or verifies a derivation by running it.
function _validate_stored_derivation(definition, record, path)
    spec = definition isa CompositeRecipe ? definition.procedure : nothing
    if isnothing(record)
        isnothing(spec) || _ioerror(path,"procedure snapshot is missing its derivation record")
        return nothing
    end
    isnothing(spec) && _ioerror(path,"derivation record has no captured recipe procedure")
    fields = (:input,:output,:expanded,:definitions,:stages,:steps,:systems,:assumptions,:environment)
    record isa NamedTuple && Set(keys(record)) == Set(fields) || _ioerror(path,"invalid derivation record fields")
    declarations = Dict(owner => Set(names) for binding in definition.inputs for (owner,names) in binding.operator_names)
    for name in (:input,:output,:expanded)
        expression = getproperty(record,name)
        expression isa DeviceExpr || _ioerror("$path/$name","derivation formula must be a native expression")
        all(ref -> ref isa OperatorRef, refs(expression,:op)) || _ioerror("$path/$name","derivation formula must use physical operators")
        if spec.mode === :same_basis
            issubset(expression_owners(expression),Set(definition.components)) ||
                _ioerror("$path/$name","derivation formula introduces an unknown physical owner")
            all(ref -> haskey(declarations,ref.owner) && ref.name in declarations[ref.owner],refs(expression,:op)) ||
                _ioerror("$path/$name","derivation formula uses an undeclared physical operator")
        end
    end
    record.systems isa Tuple && length(record.systems) == length(spec.systems) ||
        _ioerror(path,"derivation system list differs from the captured procedure")
    for (system,owner) in zip(record.systems,spec.systems)
        system isa NamedTuple && Set(keys(system)) == Set((:owner,:members)) && system.owner === owner ||
            _ioerror(path,"invalid derivation system owner or fields")
        haskey(declarations,owner) || _ioerror(path,"derivation system owner is absent from recipe inputs")
        system.members isa Tuple && all(item -> item isa Pair{Symbol,<:DeviceExpr},system.members) ||
            _ioerror(path,"invalid derivation operator members")
        names = first.(system.members)
        allunique(names) && Set(names) == declarations[owner] || _ioerror(path,"derivation operator members differ from captured inputs")
        for (name,atom) in system.members
            reference = try
                operator_reference(atom)
            catch error
                error isa InterruptException && rethrow()
                _ioerror(path,"derivation member is not a declared physical atom")
            end
            reference isa OperatorRef && reference.owner === owner && reference.name === name ||
                _ioerror(path,"derivation member identity differs from its owner and name")
        end
    end
    record.definitions isa Tuple && all(item -> item isa Pair && is_parameter(first(item)) && last(item) isa Number,record.definitions) ||
        _ioerror(path,"invalid ordered derivation definitions")
    record.stages isa Tuple && all(stage -> stage isa UnitRange{<:Integer} && !isempty(stage),record.stages) ||
        _ioerror(path,"invalid derivation stage ranges")
    next_index = 1
    for stage in record.stages
        first(stage) == next_index && last(stage) <= length(record.definitions) ||
            _ioerror(path,"derivation stages do not partition ordered definitions")
        next_index = last(stage) + 1
    end
    next_index == length(record.definitions) + 1 || _ioerror(path,"derivation stages do not cover ordered definitions")
    record.steps isa Tuple && all(step -> step isa NamedTuple && Set(keys(step)) == Set((:operation,:args,:kwargs)) &&
        step.operation isa Symbol && step.args isa Tuple && step.kwargs isa NamedTuple,record.steps) ||
        _ioerror(path,"invalid derivation step descriptions")
    record.assumptions isa Tuple || _ioerror(path,"derivation assumptions must be a tuple")
    record.environment isa NamedTuple && all(name -> haskey(record.environment,name) && getproperty(record.environment,name) isa String,
        (:julia,:quantumdevices,:symbolicquantumtheory,:symbolics,:expected_sqt_revision)) ||
        _ioerror(path,"invalid derivation environment")
    return record
end
