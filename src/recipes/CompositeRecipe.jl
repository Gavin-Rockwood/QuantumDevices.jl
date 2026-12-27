"""A named upstream recipe, its physical owners, and the consuming recipe scope."""
struct InputBinding{O <: AbstractVector{Symbol}, N <: AbstractDict}
    name::Symbol
    recipe::Union{Recipe, Symbol}
    owners::O
    scope::Symbol # identifies symbolic operators bound to this consuming node
    operator_names::N
end

# Ordered aliases are runtime data. Keep dot and Symbol indexing access without
# constructing a new NamedTuple type for every user-selected alias combination.
struct RecipeInputs
    items::Vector{InputBinding}
    RecipeInputs(items) = new(InputBinding[item for item in items])
end
recipe_value_stable(inputs::RecipeInputs) = all(recipe_value_stable, inputs)
Base.length(inputs::RecipeInputs) = length(getfield(inputs, :items))
Base.isempty(inputs::RecipeInputs) = isempty(getfield(inputs, :items))
Base.values(inputs::RecipeInputs) = copy(getfield(inputs, :items))
Base.keys(inputs::RecipeInputs) = Tuple(item.name for item in getfield(inputs, :items))
Base.pairs(inputs::RecipeInputs) = (item.name => item for item in getfield(inputs, :items))
Base.iterate(inputs::RecipeInputs, state...) = iterate(getfield(inputs, :items), state...)
Base.haskey(inputs::RecipeInputs, name::Symbol) = any(item -> item.name === name, getfield(inputs, :items))
function Base.getindex(inputs::RecipeInputs, name::Symbol)
    for item in getfield(inputs, :items)
        item.name === name && return item
    end
    throw(KeyError(name))
end
Base.getindex(inputs::RecipeInputs, index::Int) = getfield(inputs, :items)[index]
Base.getproperty(inputs::RecipeInputs, name::Symbol) = inputs[name]
Base.propertynames(inputs::RecipeInputs, private::Bool = false) = keys(inputs)

struct InputOperators
    binding::InputBinding
    owner::Union{Nothing, Symbol} # nothing until a grouped input selects a component
end

"""Internal implementation of the public `Recipe(device, components; kwargs...)` constructor."""
struct CompositeRecipe{
    C <: AbstractVector{Symbol},
    S <: AbstractDict,
    P <: AbstractDict,
    I <: AbstractVector,
    M <: AbstractDict,
} <: Recipe
    components::C
    inputs::RecipeInputs
    states::S # stable zero-based index or occupation-label requests keyed by alias
    parameters::P
    interactions::I
    max_dimension::Int
    scope::Symbol # local operator binding identity, refreshed when copying
    dressing::Bool
    dressing_options::NamedTuple
    control_maps::M
    name::Symbol
    procedure::Union{Nothing,NamedTuple}

    # Direct constructors validate options; contextual capture validates mutable declarations.
    function CompositeRecipe(components::C, inputs::Union{RecipeInputs, NamedTuple}, states::S, parameters::P,
                             interactions::I, max_dimension::Int, scope::Symbol,
                             dressing, dressing_options, control_maps::M, name::Symbol, procedure = nothing) where {C <: AbstractVector{Symbol}, S <: AbstractDict, P <: AbstractDict, I <: AbstractVector, M <: AbstractDict}
        if inputs isa NamedTuple
            all(name === binding.name for (name, binding) in pairs(inputs)) ||
                throw(ArgumentError("input aliases must match binding names"))
        end
        procedure = isnothing(procedure) ? nothing : restore_recipe_procedure(procedure)
        dressing_options = validate_recipe_dressing(dressing, dressing_options)
        new{C, S, P, I, M}(components, inputs isa RecipeInputs ? inputs : RecipeInputs(values(inputs)), states, parameters, interactions, max_dimension, scope, dressing, dressing_options, control_maps, name, procedure)
    end
end

CompositeRecipe(components,inputs,states,parameters,interactions,max_dimension,scope,
    dressing,dressing_options,control_maps;name=recipe_name(),procedure=nothing) =
    CompositeRecipe(components,inputs,states,parameters,interactions,max_dimension,scope,
        dressing,dressing_options,control_maps,recipe_name(name),procedure)

# Preserve the legacy positional constructor defaults.
CompositeRecipe(components, inputs, states, parameters, interactions, max_dimension, scope) =
    CompositeRecipe(
        components,
        inputs,
        states,
        parameters,
        interactions,
        max_dimension,
        scope,
        true,
        (;),
    )

CompositeRecipe(components,inputs,states,parameters,interactions,max_dimension,scope,dressing,dressing_options) = CompositeRecipe(components,inputs,states,parameters,interactions,max_dimension,scope,dressing,dressing_options,Dict{Symbol,AbstractControlMap}())
