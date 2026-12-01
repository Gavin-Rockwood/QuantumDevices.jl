"""A named leaf-recipe input and its ordered, zero-based retained eigenstate indices."""
struct Input{S <: AbstractVector{Int}}
    name::Symbol
    recipe::Union{Recipe, Symbol}
    states::S # zero-based eigenstate indices
end

"""Compatibility recipe composing disjoint named inputs with registered interactions."""
struct Combine{I <: AbstractVector, X <: AbstractVector, P <: AbstractDict, M <: AbstractDict} <: Recipe
    inputs::I
    interactions::X
    parameters::P
    max_dimension::Int
    dressing::Bool
    dressing_options::NamedTuple
    control_maps::M
    name::Symbol

    # Direct constructors preserve options; capture validates the complete input structure.
    function Combine(inputs::I, interactions::X, parameters::P, max_dimension::Int,
                     dressing, dressing_options, control_maps::M, name::Symbol) where {I <: AbstractVector, X <: AbstractVector, P <: AbstractDict, M <: AbstractDict}
        dressing_options = validate_recipe_dressing(dressing, dressing_options)
        new{I, X, P, M}(inputs, interactions, parameters, max_dimension, dressing, dressing_options, control_maps, name)
    end
end

function Combine(;inputs,interactions=Symbol[],parameters=Dict{Num,Number}(),
    max_dimension::Int=1000,dressing=true,dressing_options=(;),
    control_maps=Dict{Symbol,AbstractControlMap}(),name=recipe_name())
    return Combine(inputs,interactions,parameters,max_dimension,dressing,dressing_options,
        control_maps,recipe_name(name))
end
Combine(inputs,interactions,parameters,max_dimension,dressing,dressing_options,control_maps;name=recipe_name()) =
    Combine(inputs,interactions,parameters,max_dimension,dressing,dressing_options,control_maps,recipe_name(name))

# Preserve the legacy positional constructor defaults.
Combine(inputs, interactions, parameters, max_dimension) =
    Combine(inputs, interactions, parameters, max_dimension, true, (;))

Combine(inputs,interactions,parameters,max_dimension,dressing,dressing_options) = Combine(inputs,interactions,parameters,max_dimension,dressing,dressing_options,Dict{Symbol,AbstractControlMap}())
