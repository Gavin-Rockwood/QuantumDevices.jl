# Owned read-only vectors keep axis and table lengths out of concrete types.
struct _MapVector{T} <: AbstractVector{T}
    items::Vector{T}
    _MapVector{T}(items) where {T} = new{T}(collect(T, items))
end
_MapVector(items) = _MapVector{eltype(collect(items))}(items)
Base.size(value::_MapVector) = size(getfield(value, :items))
Base.IndexStyle(::Type{<:_MapVector}) = IndexLinear()
Base.getindex(value::_MapVector, index::Int) = getfield(value, :items)[index]
Base.copy(value::_MapVector) = copy(getfield(value, :items))
Base.getproperty(value::_MapVector, key::Symbol) = key === :items ? copy(value) : getfield(value, key)
function _map_vector_numbers(values, label)
    values isa AbstractVector || throw(ArgumentError("$label must be a vector"))
    all(_map_real, values) || throw(ArgumentError("$label must contain finite real numbers"))
    isempty(values) && return _MapVector{Float64}(values)
    T = foldl(promote_type, (typeof(value) for value in values))
    return _MapVector{T}(values)
end
