# Snapshot collections own their backing storage. Public properties return copies;
# internal access uses getfield so reading a snapshot never copies its collection.
struct RecipeVector{T} <: AbstractVector{T}
    items::Vector{T}
    RecipeVector{T}(items::AbstractVector) where {T} = new{T}(copyto!(Vector{T}(undef, length(items)), items))
end
# Freeze vector elements in their original order, without encoding length in types.
function RecipeVector(source)
    items = [freeze_recipe_value(item) for item in source]
    T = isempty(items) ? eltype(source) : reduce(typejoin, typeof(item) for item in items)
    return RecipeVector{T}(items)
end

struct RecipeArray{T, N} <: AbstractArray{T, N}
    items::Vector{T}
    dimensions::NTuple{N, Int}
    function RecipeArray{T, N}(items::AbstractVector, dimensions::NTuple{N, Int}) where {T, N}
        prod(dimensions) == length(items) || throw(DimensionMismatch("snapshot array dimensions differ from storage"))
        return new{T, N}(copyto!(Vector{T}(undef, length(items)), items), dimensions)
    end
end
# Preserve array shape while freezing its linear element storage.
function RecipeArray(source::AbstractArray{T, N}) where {T, N}
    items = [freeze_recipe_value(item) for item in vec(source)]
    Value = isempty(items) ? T : reduce(typejoin, typeof(item) for item in items)
    return RecipeArray{Value, N}(items, size(source))
end

struct RecipeMap{K, V} <: AbstractDict{K, V}
    items::Vector{Pair{K, V}}
    function RecipeMap{K, V}(items::AbstractVector) where {K, V}
        return new{K, V}(copyto!(Vector{Pair{K, V}}(undef, length(items)), items))
    end
end
# Preserve dictionary iteration order and freeze keys and values.
function RecipeMap(source::AbstractDict{K, V}) where {K, V}
    items = [freeze_recipe_value(key) => freeze_recipe_value(value) for (key, value) in source]
    Key = isempty(items) ? K : reduce(typejoin, typeof(first(item)) for item in items)
    Value = isempty(items) ? V : reduce(typejoin, typeof(last(item)) for item in items)
    return RecipeMap{Key, Value}(items)
end

function Base.getproperty(value::Union{RecipeVector, RecipeArray, RecipeMap}, name::Symbol)
    return name === :items ? copy(getfield(value, :items)) : getfield(value, name)
end


# Supported collections are copied recursively; callables retain their identity.
freeze_recipe_value(value::AbstractDict) = RecipeMap(value)
freeze_recipe_value(value::UnitRange{<:Integer}) = value
freeze_recipe_value(value::AbstractVector) = RecipeVector(value)
freeze_recipe_value(value::AbstractArray) = RecipeArray(value)
freeze_recipe_value(value::Tuple) = map(freeze_recipe_value, value)
freeze_recipe_value(value::Pair) =
    freeze_recipe_value(first(value)) => freeze_recipe_value(last(value))
freeze_recipe_value(value::NamedTuple) = map(freeze_recipe_value, value)
freeze_recipe_value(value::Function) = value
recipe_value_stable(value::Union{Function, Number, Symbol, String}) = true
# Native algebra trees are semantic values; inspect the public expression leaves
# rather than SQT's mutable memoization and internal symbolic storage.
recipe_value_stable(value::DeviceExpr) = recipe_value_stable(expression_key(value))
recipe_value_stable(value::Union{RecipeVector, RecipeArray, RecipeMap}) = all(recipe_value_stable, value)
# Immutable custom values are accepted only when their fields are also stable.
function recipe_value_stable(value)
    ismutable(value) && return false
    return all(recipe_value_stable(getfield(value, field)) for field = 1:fieldcount(typeof(value)))
end
# Reject unsupported mutable payloads rather than silently sharing them.
function freeze_recipe_value(value)
    recipe_value_stable(value) || throw(
        ArgumentError(
            "unsupported mutable recipe value $(typeof(value)); use an immutable value or supported collection",
        ),
    )
    return value
end
# Drafts recover ordinary mutable collections from captured storage.
thaw_recipe_value(value::RecipeMap) = Dict(key => thaw_recipe_value(item) for (key, item) in value)
thaw_recipe_value(value::RecipeVector) = isempty(value) ? eltype(value)[] : [thaw_recipe_value(item) for item in value]
thaw_recipe_value(value::Tuple) = map(thaw_recipe_value, value)
thaw_recipe_value(value::NamedTuple) = map(thaw_recipe_value, value)
thaw_recipe_value(value) = value

thaw_recipe_value(value::Pair) = thaw_recipe_value(first(value)) => thaw_recipe_value(last(value))

# Recover multidimensional array shape from linear snapshot storage.
function thaw_recipe_value(value::RecipeArray)
    items = isempty(value) ? eltype(value)[] : [thaw_recipe_value(item) for item in getfield(value, :items)]
    return reshape(items, size(value))
end

# Read-only recipe snapshot collection access
Base.size(items::RecipeVector) = (length(getfield(items, :items)),)
Base.IndexStyle(::Type{<:RecipeVector}) = IndexLinear()
Base.getindex(items::RecipeVector, index::Int) = getfield(items, :items)[index]
Base.copy(items::RecipeVector) = copy(getfield(items, :items))
Base.similar(::RecipeVector, ::Type{T}, dimensions::Dims) where {T} = Array{T}(undef, dimensions)
Base.length(map::RecipeMap) = length(getfield(map, :items))
Base.iterate(map::RecipeMap, state...) = iterate(getfield(map, :items), state...)
Base.haskey(map::RecipeMap, key) = any(isequal(first(item), key) for item in getfield(map, :items))
Base.get(map::RecipeMap, key, default) = haskey(map, key) ? map[key] : default
Base.copy(map::RecipeMap) = Dict(map)
Base.merge(map::RecipeMap, other::AbstractDict) = merge(Dict(map), other)
function Base.getindex(map::RecipeMap, key)
    for (stored, value) in map
        isequal(stored, key) && return value
    end
    return throw(KeyError(key))
end

Base.show(io::IO, map::RecipeMap) = show(io, Dict(map))
Base.show(io::IO, items::RecipeVector) = show(io, collect(items))

Base.size(items::RecipeArray) = items.dimensions
Base.IndexStyle(::Type{<:RecipeArray}) = IndexLinear()
Base.getindex(items::RecipeArray, index::Int) = getfield(items, :items)[index]
Base.similar(::RecipeArray, ::Type{T}, dimensions::Dims) where {T} = Array{T}(undef, dimensions)
