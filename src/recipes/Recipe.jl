"""
    Recipe

Persistent model construction definition. Use `Recipe(device, components; kwargs...)`
or `Recipe(upstream; kwargs...)` to combine or reduce upstream recipes. Construction
captures symbolic declarations; `build` resolves operating points and creates matrices.
`Leaf`, `Combine`, and `Input` remain lower-level compatibility interfaces.
Each recipe has a Symbol `name`, supplied as a string or Symbol or generated once
as a random UUID string. Copies, drafts and saved definitions preserve it.
The read-only `recipe.hash` fingerprints declaration content, excluding the recipe
name, local scope identities and dictionary insertion order. It is derived on access, including
for editable drafts. Callable identity makes fingerprints process-local; equality
must still be checked after a hash match.
"""
abstract type Recipe end

function recipe_name(name=string(uuid4()))
    name isa Union{Symbol,AbstractString} && !isempty(string(name)) ||
        throw(ArgumentError("recipe name must be a nonempty Symbol or string"))
    return Symbol(name)
end
