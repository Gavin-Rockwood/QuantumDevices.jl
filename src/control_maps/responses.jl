# Runtime interpolation guards support only; no clipping, root finding or model work.
function _table_value(xs,ys,x)
    first(xs) <= x <= last(xs) || throw(DomainError(x,"outside tabulated control map support"))
    lo, hi = 1, length(xs)
    while lo < hi
        mid = (lo+hi+1)÷2
        if xs[mid] <= x
            lo = mid
        else
            hi = mid-1
        end
    end
    i = min(lo,length(xs)-1)
    return ys[i] + (ys[i+1]-ys[i]) * ((x-xs[i])/(xs[i+1]-xs[i]))
end

struct _SampledResponse{P,V}
    points::P
    values::V
    function _SampledResponse(points, values; interpolation=:linear, extrapolation=:error)
        interpolation === :linear || throw(ArgumentError("only interpolation=:linear is supported"))
        extrapolation === :error || throw(ArgumentError("only extrapolation=:error is supported"))
        xs = _map_vector_numbers(points, "sample points")
        ys = _map_vector_numbers(values, "sample values")
        length(xs) == length(ys) >= 2 || throw(ArgumentError("sample tables need matching lengths of at least two"))
        all(xs[i] < xs[i+1] for i in 1:length(xs)-1) || throw(ArgumentError("sample points must increase strictly"))
        return new{typeof(xs),typeof(ys)}(xs, ys)
    end
end
"""
    PolynomialResponse(coefficients)

A scalar response with finite real coefficients in ascending power order.
Called as `response(x, nothing)`; coefficients are copied into read-only storage.
"""
struct PolynomialResponse{T}
    coefficients::_MapVector{T}
    function PolynomialResponse(coefficients)
        data = _map_vector_numbers(coefficients, "polynomial coefficients")
        isempty(data) && throw(ArgumentError("polynomial coefficients cannot be empty"))
        return new{eltype(data)}(data)
    end
end
function (response::PolynomialResponse)(x, ::Nothing)
    result = last(response.coefficients)
    for i in length(response.coefficients)-1:-1:1
        result = result*x + response.coefficients[i]
    end
    return result
end
struct _FunctionResponse{F,P}
    callable::F
    parameters::P
    scalar::Bool
end
function _validate_map_callable(value)
    value isa Union{Nothing,Symbol,String,Bool} && return true
    value isa Number && (_map_real(value) || throw(ArgumentError("captured numbers must be finite real values")); return true)
    value isa Union{Module,Type} && throw(ArgumentError("unsupported callable capture $(typeof(value))"))
    value isa _MapVector && return all(_validate_map_callable, value)
    ismutable(value) && throw(ArgumentError("control map callables cannot capture mutable state ($(typeof(value)))"))
    for i in 1:fieldcount(typeof(value))
        _validate_map_callable(getfield(value, i))
    end
    return true
end
function _FunctionResponse(f, parameters; scalar)
    _validate_map_callable(f)
    data = isnothing(parameters) ? nothing : _map_vector_numbers(parameters, "response parameters")
    applicable(f, scalar ? 0.0 : _MapVector([0.0]), data) || throw(ArgumentError("response must accept (input, parameters)"))
    f isa PolynomialResponse && !isnothing(data) && throw(ArgumentError("PolynomialResponse requires parameters=nothing"))
    return _FunctionResponse(f, data, scalar)
end
_response_content(response::_SampledResponse) = (:sampled, response.points, response.values)
_response_content(response::_FunctionResponse) = (:function, _callable_content(response.callable), response.parameters, response.scalar)
_callable_content(response::PolynomialResponse) = (:polynomial, response.coefficients)
struct _MapCallableIdentity{F}
    callable::F
end
Base.isequal(a::_MapCallableIdentity, b::_MapCallableIdentity) = a.callable === b.callable
Base.hash(value::_MapCallableIdentity, h::UInt) = hash(objectid(value.callable), h)
_callable_content(f) = _MapCallableIdentity(f)

# Numeric response used only to migrate archived matrix conversions.
struct _MatrixResponse{T}
    coefficients::_MapVector{T}
    offset::_MapVector{T}
    rows::Int
    columns::Int
    function _MatrixResponse(coefficients::AbstractMatrix, offset)
        size(coefficients, 1) == length(offset) || throw(ArgumentError("matrix response offset width differs"))
        data = _map_vector_numbers(vcat(vec(coefficients), collect(offset)), "matrix response coefficients")
        n = length(coefficients)
        return new{eltype(data)}(_MapVector(data[1:n]), _MapVector(data[n+1:end]), size(coefficients)...)
    end
end
function (response::_MatrixResponse)(values, ::Nothing)
    length(values) == response.columns || throw(ArgumentError("matrix response input width differs"))
    return [response.offset[i] + sum(response.coefficients[i+(j-1)*response.rows]*values[j] for j in 1:response.columns) for i in 1:response.rows]
end
_callable_content(response::_MatrixResponse) = (:matrix, response.coefficients, response.offset, response.rows, response.columns)
