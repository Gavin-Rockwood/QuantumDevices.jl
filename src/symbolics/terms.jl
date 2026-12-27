# Native inspection preserves whole operator words before any projection.
function terms(expression::DeviceExpr)
    isempty(SQT.domain_conditions(expression)) ||
        throw(ArgumentError("operator expression has unresolved scalar domain conditions"))
    expression_owners(expression)
    result = Tuple{Tuple,Number}[]
    for term in SQT.terms(SQT.expand(expression))
        coefficient = SQT.coefficient(term)
        coefficient isa Number || throw(ArgumentError("unsupported scalar coefficient"))
        isequal(coefficient, 0) && continue
        word = Tuple{Union{OperatorRef,BoundOperatorRef},Bool}[]
        factors = try
            SQT.operator_factors(term)
        catch error
            if error isa ArgumentError && has_scalar_operator_sum(term)
                throw(ArgumentError("operator scalar offsets require a typed identity: use n - n^0 instead of n - 1"))
            end
            rethrow()
        end
        for factor in factors
            if SQT.is_identity_operator(factor)
                identity_owner(factor)
                continue
            end
            adj = SQT.is_adjoint_factor(factor)
            push!(word, (operator_reference(adj ? factor' : factor), adj))
        end
        push!(result, (Tuple(word), coefficient))
    end
    return result
end

function has_scalar_operator_sum(expression::DeviceExpr)
    operands = children(expression)
    if expression.method === (+)
        supports = map(operand -> isempty(SQT.domain(operand)), operands)
        any(supports) && !all(supports) && return true
    end
    return any(has_scalar_operator_sum, operands)
end
