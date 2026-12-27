function scalar_variables(value::Complex)
    return union(Set(Symbolics.get_variables(real(value))), Set(Symbolics.get_variables(imag(value))))
end
scalar_variables(value) = Set(Symbolics.get_variables(value))

function refs(expression::DeviceExpr, kind)
    kind === :op && return Set(operator_reference(atom) for atom in expression_atoms(expression))
    kind === :param || return Set{Any}()
    result = Set{Any}()
    function visit(node)
        info = expression_node(node)
        first(info) === :val && union!(result, scalar_variables(info[2]))
        foreach(visit, children(node))
    end
    visit(expression)
    return result
end

"""Extract the native scalar coefficient of an operator-free expression."""
function scalar_expression(expression::DeviceExpr)
    isempty(refs(expression, :op)) && isempty(SQT.operator_factors(expression)) ||
        throw(ArgumentError("expected scalar coefficient"))
    return SQT.coefficient(expression)
end
scalar_expression(value::Number) = value

function validate_evaluation_parameters(variables, parameters)
    for parameter in variables
        if haskey(parameters, parameter) && !physical_value(parameters[parameter])
            throw(ArgumentError("physical input $parameter must be a finite real number"))
        end
    end
    return nothing
end

"""Evaluate complete ordered words using operators in a common coordinate basis."""
function evaluate(expression::DeviceExpr, parameters, operators)
    validate_evaluation_parameters(refs(expression, :param), parameters)
    products = terms(expression)
    has_support = !isempty(SQT.domain(expression))
    unit = nothing
    if has_support
        isempty(operators) && throw(ArgumentError("typed operator expressions require operator bindings"))
        first_operator = first(values(operators))
        unit = one(first_operator)
        all(values(operators)) do operator
            size(operator) == size(first_operator) &&
                (!hasproperty(first_operator, :dims) || operator.dims == first_operator.dims)
        end || throw(ArgumentError("operator bindings must share compatible dimensions"))
    end
    result = has_support ? 0 * unit : 0
    for (word, coefficient) in products
        value = scalar_value(coefficient, parameters)
        if isempty(word)
            result += has_support ? value * unit : value
        else
            product = mapreduce(factor -> factor[2] ? adjoint(operators[factor[1]]) : operators[factor[1]], *, word)
            result += value * product
        end
    end
    return result
end

function evaluate(value::Number, parameters, operators)
    validate_evaluation_parameters(scalar_variables(value), parameters)
    return scalar_value(value, parameters)
end
