"""
    RawRecipe

A reusable, callable model recipe declared by `@model_recipe`. `name` identifies
its declaration, `inputs` lists physical role names, and `keywords` lists its
keyword arguments. `keyword_defaults` records unevaluated default expressions;
required keywords are absent. `body` retains passive declaration syntax for inspection.
Calling with components captures a `PreparedRecipe`;
calling with a device first returns a concrete `Recipe` tree.
"""
struct RawRecipe{P,F,K<:Tuple,D<:NamedTuple} <: Recipe
    name::Union{Nothing,Symbol}
    inputs::Tuple{Vararg{Symbol}}
    keywords::K
    keyword_defaults::D
    prepare::P
    materialize::F
    body::Expr
end

function (recipe::RawRecipe)(components...; kwargs...)
    prepared = getfield(recipe,:prepare)(components...;kwargs...)
    return PreparedRecipe(prepared.definition,prepared.inputs,prepared.arguments,recipe)
end

function unprepared_recipe_error(recipe::RawRecipe)
    name = isnothing(recipe.name) ? "recipe" : string(recipe.name)
    throw(ArgumentError("$name is an unprepared model recipe; call $name(components...; keywords...) first, then pass the PreparedRecipe and device"))
end

function Base.getproperty(recipe::RawRecipe, name::Symbol)
    hasfield(typeof(recipe),name) && return getfield(recipe,name)
    return unprepared_recipe_error(recipe)
end
Base.propertynames(recipe::RawRecipe, private::Bool=false) = private ?
    fieldnames(typeof(recipe)) : (:name,:inputs,:keywords,:keyword_defaults)

function Base.show(io::IO, recipe::RawRecipe)
    print(io,"RawRecipe(",isnothing(recipe.name) ? "anonymous" : recipe.name,"; inputs=",recipe.inputs)
    isempty(recipe.keywords) || print(io,", keywords=",recipe.keywords)
    return print(io,")")
end

"""
    PreparedRecipe(definition, inputs::NamedTuple, arguments::NamedTuple, recipe)

A component-bound recipe declaration awaiting a device context. `inputs` preserves
physical header roles, `arguments` records keyword values, `recipe` retains the
callable declaration, and `definition` holds the captured operation tree. Capture performs no numerical work. Use
`materialize_recipe(device, recipe)` to obtain the ordinary `Recipe` tree.
"""
struct PreparedRecipe{D,I<:NamedTuple,A<:NamedTuple,R}
    definition::D
    inputs::I
    arguments::A
    recipe::R
end

PreparedRecipe(definition, inputs::NamedTuple, arguments::NamedTuple) =
    PreparedRecipe(definition, inputs, arguments, nothing)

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

function finish_prepared_recipe(value, inputs, arguments, declarations, free_context=nothing)
    value isa PreparedRecipe && (value = value.definition)
    value isa Union{RecipeDeclaration,Recipe} || throw(ArgumentError("@model_recipe return must be a recipe declaration"))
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
    value = finish_free_declarations(value,free_context)
    return PreparedRecipe(value,inputs,capture_declaration_value(arguments))
end

struct DeferredRecipe end

"""
    materialize_recipe(device, recipe::PreparedRecipe)::Recipe

Resolve captured operation declarations against registered physical components.
Interactions and default dimensions are captured through the ordinary `Recipe`
constructors. This does not generate operators or execute symbolic procedures.
"""
function materialize_recipe(device, recipe::PreparedRecipe)::Recipe
    if recipe.definition isa DeferredRecipe
        return recipe.recipe(device,Tuple(recipe.inputs)...;recipe.arguments...)
    end
    return materialize_declaration(device,recipe.definition,Dict{Symbol,Int}())
end

# Shorthand is restricted to direct role.field reads inside @model_recipe.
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

function Base.show(io::IO, prepared::PreparedRecipe)
    name = isnothing(prepared.recipe) || isnothing(prepared.recipe.name) ? "anonymous" : prepared.recipe.name
    bindings = map(value -> value isa Component ? value.name : value,prepared.inputs)
    print(io,"PreparedRecipe(",name,"; inputs=",bindings)
    isempty(prepared.arguments) || print(io,", arguments=",prepared.arguments)
    return print(io,")")
end

# Reusable declarations need physical inputs before entering concrete tree APIs.
snapshot_recipe(device, recipe::RawRecipe; kwargs...) = unprepared_recipe_error(recipe)
copy_recipe_tree(device, recipe::RawRecipe, frozen; kwargs...) = unprepared_recipe_error(recipe)
materialize_recipe(device, recipe::RawRecipe) = unprepared_recipe_error(recipe)
draft(recipe::RawRecipe) = unprepared_recipe_error(recipe)
