"""
    PreparedRecipe(definition, inputs::NamedTuple, arguments::NamedTuple)

A component-bound recipe declaration awaiting a device context. `inputs` preserves
physical header roles, `arguments` records keyword values, and `definition` holds
the captured operation tree. Capture performs no numerical work. Use
`materialize_recipe(device, recipe)` to obtain the ordinary `Recipe` tree.
"""
struct PreparedRecipe{D,I<:NamedTuple,A<:NamedTuple}
    definition::D
    inputs::I
    arguments::A
end

# Internal declarations contain evaluated data, never executable recipe source.
struct RecipeDeclaration
    operation::Symbol
    sources::Tuple
    options::NamedTuple
    alias::Symbol
    identity::Symbol
end

function named_recipe_declaration(value, name::Symbol, declarations)
    value isa PreparedRecipe && (value = value.definition)
    value isa RecipeDeclaration || return value
    named = RecipeDeclaration(value.operation,value.sources,value.options,name,value.identity)
    index = findfirst(item -> item.identity === value.identity,declarations)
    isnothing(index) || (declarations[index] = named)
    return named
end
named_recipe_declaration(values::Tuple, names::Tuple, declarations) =
    map((value,name) -> named_recipe_declaration(value,name,declarations),values,names)

function finish_prepared_recipe(value, inputs, arguments, declarations)
    value isa PreparedRecipe && (value = value.definition)
    value isa Union{RecipeDeclaration,Recipe} || throw(ArgumentError("@recipe return must be a recipe declaration"))
    reachable = Set{Symbol}()
    function visit(source)
        source = recipe_declaration_source(source)
        source isa RecipeDeclaration || return
        push!(reachable,source.identity)
        foreach(visit,source.sources)
    end
    visit(value)
    for declaration in declarations
        declaration.identity in reachable || throw(ArgumentError(
            "disconnected recipe stage $(declaration.alias): every stage must feed the returned result"))
    end
    owners = declaration_owners(value)
    expected = reduce(vcat,declaration_owners.(Tuple(inputs));init=Symbol[])
    allunique(expected) || throw(ArgumentError("recipe header roles must refer to distinct physical components"))
    Set(owners) == Set(expected) || throw(ArgumentError("returned recipe must include every header component"))
    return PreparedRecipe(value,inputs,capture_declaration_value(arguments))
end

"""
    materialize_recipe(device, recipe::PreparedRecipe)::Recipe

Resolve captured operation declarations against registered physical components.
Interactions and default dimensions are captured through the ordinary `Recipe`
constructors. This does not generate operators or execute symbolic procedures.
"""
materialize_recipe(device, recipe::PreparedRecipe)::Recipe =
    materialize_declaration(device,recipe.definition,Dict{Symbol,Int}())

# Shorthand is restricted to direct role.field reads inside @recipe.
function recipe_role_property(component::Component, name::Symbol)
    hasfield(typeof(component),name) && return getfield(component,name)
    key = string(name)
    variable,operator = haskey(component.variables,key),haskey(component.operators,key)
    variable && operator && throw(ArgumentError("ambiguous component shorthand $name; use variables or operators explicitly"))
    variable && return component.variables[key]
    operator && return component.operators[key]
    return getproperty(component,name)
end
recipe_role_property(value,name::Symbol) = getproperty(value,name)
