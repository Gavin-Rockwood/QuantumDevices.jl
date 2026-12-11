"""Read-only scalar values indexed by identity or an unambiguous full name.

Iteration and keys contain symbolic identities only. String and Symbol selectors
are exact printed names, with no inferred component-local aliases.
"""
struct ParameterValues{V} <: AbstractDict{Num,V}
    _values::Dict{Num,V}
    _names::Dict{String,Num}
    _ambiguous::Set{String}
end

function ParameterValues(source::AbstractDict)
    all(is_parameter, keys(source)) ||
        throw(ArgumentError("parameter keys must be atomic Symbolics scalar variables"))
    all(value -> ismissing(value) || concrete_parameter_value(value), values(source)) ||
        throw(ArgumentError("parameter values must be finite concrete numbers or missing"))
    V = any(ismissing, values(source)) ? Union{Missing,Number} : Number
    stored = Dict{Num,V}(source)
    names = Dict{String,Num}()
    ambiguous = Set{String}()
    for variable in keys(stored)
        name = string(variable)
        if haskey(names, name) && !isequal(names[name], variable)
            push!(ambiguous, name)
        else
            names[name] = variable
        end
    end
    return ParameterValues{V}(stored, names, ambiguous)
end
ParameterValues(source::ParameterValues) = source

function Base.getproperty(parameters::ParameterValues, name::Symbol)
    name in (:_values, :_names, :_ambiguous) && return copy(getfield(parameters, name))
    return getfield(parameters, name)
end

function parameter_identity(parameters::ParameterValues, key::Num)
    haskey(getfield(parameters, :_values), key) || throw(KeyError(key))
    return key
end
function parameter_identity(parameters::ParameterValues, key::Union{AbstractString,Symbol})
    name = string(key)
    name in getfield(parameters, :_ambiguous) && throw(ArgumentError(
        "ambiguous parameter name $(repr(name)); select a symbolic identity"))
    return getfield(parameters, :_names)[name]
end

Base.length(parameters::ParameterValues) = length(getfield(parameters, :_values))
Base.iterate(parameters::ParameterValues, state...) = iterate(getfield(parameters, :_values), state...)
Base.getindex(parameters::ParameterValues, key::Union{Num,AbstractString,Symbol}) =
    getfield(parameters, :_values)[parameter_identity(parameters, key)]
Base.haskey(parameters::ParameterValues, key::Num) = haskey(getfield(parameters, :_values), key)
function Base.haskey(parameters::ParameterValues, key::Union{AbstractString,Symbol})
    name = string(key)
    name in getfield(parameters, :_ambiguous) && throw(ArgumentError(
        "ambiguous parameter name $(repr(name)); select a symbolic identity"))
    return haskey(getfield(parameters, :_names), name)
end
Base.haskey(::ParameterValues, key) = false
Base.get(parameters::ParameterValues, key, default) = haskey(parameters, key) ? parameters[key] : default
Base.copy(parameters::ParameterValues) = copy(getfield(parameters, :_values))
Base.merge(parameters::ParameterValues, other::AbstractDict) = merge(copy(parameters), other)
Base.show(io::IO, parameters::ParameterValues) = show(io, getfield(parameters, :_values))
recipe_value_stable(parameters::ParameterValues) = all(recipe_value_stable, parameters)
freeze_recipe_value(parameters::ParameterValues) = parameters
thaw_recipe_value(parameters::ParameterValues) = copy(parameters)

# Symbolics uses unwrapped scalar keys internally; its numerical boundary reads
# the canonical Dict directly, without exposing raw symbolic keys as user aliases.
scalar_parameter_values(parameters::ParameterValues) = getfield(parameters, :_values)
