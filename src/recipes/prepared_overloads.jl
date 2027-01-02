# Device-aware entry points materialize the same ordinary recipe tree.
build(device::QuantumDevice, recipe::PreparedRecipe;
    dressed_threads=nothing, tracking_threads=missing, kwargs...) =
    build(device,materialize_recipe(device,recipe);dressed_threads,tracking_threads,kwargs...)
build(device::QuantumDevice, recipe::PreparedRecipe, parameters;
    dressed_threads=nothing, tracking_threads=missing, kwargs...) =
    build(device,recipe;parameters,dressed_threads,tracking_threads,kwargs...)
derive(device::QuantumDevice, recipe::PreparedRecipe) = derive(device,materialize_recipe(device,recipe))
get_hamiltonian(device::QuantumDevice, recipe::PreparedRecipe) = get_hamiltonian(device,materialize_recipe(device,recipe))
graph(device::QuantumDevice, recipe::PreparedRecipe) = graph(device,materialize_recipe(device,recipe))
function bake(device::QuantumDevice, recipe::PreparedRecipe;
    dressed_threads=nothing, tracking_threads=missing, kwargs...)
    baked = bake(device,materialize_recipe(device,recipe);dressed_threads,tracking_threads,kwargs...)
    aliases = Dict{Tuple,Symbol}()
    prepared_baked_aliases!(aliases,baked.branch,recipe.definition)
    return BakedRecipe(baked.branch,baked.parameters,baked.free,aliases)
end

# Only display names cross this boundary; evaluation keeps the original aliases.
function prepared_baked_aliases!(aliases,branch,declaration,path=())
    declaration = recipe_declaration_source(declaration)
    declaration isa RecipeDeclaration || return nothing
    if declaration.operation in (:free,:nested,:numerical)
        return prepared_baked_aliases!(aliases,branch,only(declaration.sources),path)
    end
    length(branch.children) == length(declaration.sources) || return nothing
    for (index,source) in enumerate(declaration.sources)
        source = recipe_declaration_source(source)
        if length(branch.children) == 1 && source isa RecipeDeclaration &&
            source.alias != source.operation
            aliases[(path...,index)] = source.alias
        end
        prepared_baked_aliases!(aliases,branch.children[index],source,(path...,index))
    end
    return nothing
end

(recipe::RawRecipe)(device::QuantumDevice, components...; kwargs...) =
    getfield(recipe,:materialize)(device,components...;kwargs...)

# Reusable declarations need physical inputs before entering concrete tree APIs.
build(device::QuantumDevice, recipe::RawRecipe; kwargs...) = unprepared_recipe_error(recipe)
build(device::QuantumDevice, recipe::RawRecipe, parameters; kwargs...) = unprepared_recipe_error(recipe)
derive(device::QuantumDevice, recipe::RawRecipe) = unprepared_recipe_error(recipe)
get_hamiltonian(device::QuantumDevice, recipe::RawRecipe) = unprepared_recipe_error(recipe)
graph(recipe::RawRecipe) = unprepared_recipe_error(recipe)
graph(device::QuantumDevice, recipe::RawRecipe) = unprepared_recipe_error(recipe)
bake(device::QuantumDevice, recipe::RawRecipe; kwargs...) = unprepared_recipe_error(recipe)
