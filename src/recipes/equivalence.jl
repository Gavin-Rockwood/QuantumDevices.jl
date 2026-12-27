# Callables are declarations, never evaluated by recipe comparison.
struct RecipeCallableIdentity
    callable::Function
end
Base.isequal(a::RecipeCallableIdentity, b::RecipeCallableIdentity) = a.callable === b.callable
Base.:(==)(a::RecipeCallableIdentity, b::RecipeCallableIdentity) = isequal(a,b)
Base.hash(value::RecipeCallableIdentity, seed::UInt) = hash(objectid(value.callable),seed)

_recipe_key(value::Function, scopes) = RecipeCallableIdentity(value)
_recipe_key(value::DeviceExpr, scopes) = (:expression,
    expression_key(value, leaf -> _recipe_key(leaf, scopes)))
_recipe_key(value::Number, scopes) = (:number,typeof(value),value)
_recipe_key(value::Union{Symbol,AbstractString,Nothing,Missing,Type}, scopes) = value
_recipe_key(value::AbstractDict, scopes) = Dict(_recipe_key(k,scopes)=>_recipe_key(v,scopes) for (k,v) in value)
_recipe_array_eltype(::Type{T}) where {T} = T <: Union{Recipe,Interaction,Input,InputBinding} ? :declarations : T
_recipe_key(value::AbstractArray, scopes) = (:array,_recipe_array_eltype(eltype(value)),size(value),Any[_recipe_key(v,scopes) for v in value])
_recipe_key(value::RecipeInputs, scopes) = (:namedtuple, Symbol[item.name for item in value], Any[_recipe_key(v,scopes) for v in value])
_recipe_key(value::NamedTuple, scopes) = (:namedtuple,keys(value),map(v->_recipe_key(v,scopes),values(value)))
_recipe_key(value::Tuple, scopes) = (:tuple,map(v->_recipe_key(v,scopes),value))
_recipe_sequence_key(value,scopes) = (:recipe_sequence,size(value),Any[_recipe_key(v,scopes) for v in value])
function _recipe_field_key(value,field,scopes)
    item = getfield(value,field)
    logical_sequence = value isa Recipe && field in (:components,:inputs,:interactions) ||
        value isa Input && field === :states
    return logical_sequence && item isa AbstractArray ? _recipe_sequence_key(item,scopes) : _recipe_key(item,scopes)
end
function _recipe_key(value::BoundOperatorRef, scopes)
    scope = haskey(scopes,value.scope) ? (:local,scopes[value.scope]) : (:foreign,value.scope)
    return (:bound_operator,scope,value.input,_recipe_key(value.physical,scopes))
end
function _recipe_key(value::CompositeRecipe, scopes)
    local_scopes = copy(scopes)
    local_scopes[value.scope] = length(scopes) + 1
    return (:composite,Tuple(name === :scope ? (:local,local_scopes[value.scope]) :
        _recipe_field_key(value,name,local_scopes) for name in fieldnames(typeof(value)) if name !== :name))
end
function _recipe_key(value::InputBinding, scopes)
    scope = haskey(scopes,value.scope) ? (:local,scopes[value.scope]) : (:foreign,value.scope)
    return (:input_binding,value.name,_recipe_key(value.recipe,scopes),
        _recipe_sequence_key(value.owners,scopes),scope,
        Dict(_recipe_key(owner,scopes)=>_recipe_sequence_key(names,scopes) for (owner,names) in value.operator_names))
end
function _recipe_key(value::Union{Leaf,Combine,Input,Interaction}, scopes)
    return (Base.typename(typeof(value)).wrapper,
        Tuple(_recipe_field_key(value,name,scopes) for name in fieldnames(typeof(value)) if !(value isa Recipe && name === :name)))
end
function _recipe_key(value, scopes)
    fieldcount(typeof(value)) == 0 && return value
    return (typeof(value),
        Tuple(_recipe_key(getfield(value,name),scopes) for name in fieldnames(typeof(value))))
end

# Keys preserve declaration fields and sequence order, while ignoring recipe
# names, collection storage and dictionary insertion order. Only lexical operator
# scope identities vary. Numeric/custom metadata array element types remain part
# of the key; builtin declaration sequences do not depend on decoded eltypes.
recipe_key(recipe::Recipe) = _recipe_key(recipe,Dict{Symbol,Int}())
recipe_hash(recipe::Recipe) = hash(recipe_key(recipe))
recipe_equivalent(a::Recipe,b::Recipe) = isequal(recipe_key(a),recipe_key(b))
