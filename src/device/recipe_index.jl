# Derived only: registry edits are discovered by identity before each lookup.
mutable struct RecipeIndex
    entries::Dict{Symbol,Tuple{Recipe,Bool,UInt,Any}}
    buckets::Dict{UInt,Vector{Symbol}}
end
RecipeIndex() = RecipeIndex(Dict{Symbol,Tuple{Recipe,Bool,UInt,Any}}(),Dict{UInt,Vector{Symbol}}())

function refresh_recipe_index!(device)
    index = getfield(device,:_recipe_index)
    for name in setdiff(keys(index.entries),keys(device.recipes))
        delete!(index.entries,name)
    end
    empty!(index.buckets)
    for (name,recipe) in device.recipes
        old = get(index.entries,name,nothing)
        if isnothing(old) || old[1] !== recipe || !old[2]
            key = recipe_key(recipe)
            index.entries[name] = (recipe,recipe_value_stable(recipe),hash(key),key)
        end
        fingerprint = index.entries[name][3]
        push!(get!(index.buckets,fingerprint,Symbol[]),name)
    end
    return index
end

function equivalent_recipe_name(device,recipe)
    key = recipe_key(recipe)
    index = refresh_recipe_index!(device)
    for name in sort!(copy(get(index.buckets,hash(key),Symbol[]));by=string)
        isequal(key,index.entries[name][4]) && return name
    end
    return nothing
end
