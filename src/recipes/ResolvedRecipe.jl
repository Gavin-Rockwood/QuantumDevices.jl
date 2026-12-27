"""Captured recipe provenance, resolved inputs, and optional stage operator assignments.

Built stages own their physical Hamiltonian and complete numerical products in
that stage's coordinates. Provenance-only and historical captures may lack
assignments. Numerical dictionaries and their QuantumObjects retain ordinary
mutability; attaching them never duplicates their storage.
"""
struct ResolvedRecipe{P <: AbstractDict, I <: AbstractVector, O, W}
    definition::Recipe
    parameters::P
    inputs::I
    derivation::Union{Nothing,NamedTuple}
    hamiltonian::Union{Nothing,DeviceExpr}
    operators::O
    operator_products::W
    # IO restores validated scopes and optional historical assignments directly.
    function ResolvedRecipe(definition::Recipe, parameters, inputs, ::Val{:stored};
        derivation=nothing,hamiltonian=nothing,operators=nothing,operator_products=nothing)
        validate_parameter_values(parameters)
        validate_recipe_assignments(hamiltonian,operators,operator_products)
        values = ParameterValues(parameters)
        upstream = resolved_recipe_inputs(inputs)
        return new{typeof(values),typeof(upstream),typeof(operators),typeof(operator_products)}(
            definition,values,upstream,freeze_recipe_value(derivation),hamiltonian,operators,operator_products)
    end
    # Capture definitions independently; stage assignments already own their arrays.
    function ResolvedRecipe(definition::Recipe, parameters, inputs;
        derivation=nothing,hamiltonian=nothing,operators=nothing,operator_products=nothing)
        captured = snapshot_recipe(nothing, definition)
        validate_parameter_values(parameters)
        validate_recipe_assignments(hamiltonian,operators,operator_products)
        values = ParameterValues(parameters)
        upstream = resolved_recipe_inputs(inputs)
        return new{typeof(values),typeof(upstream),typeof(operators),typeof(operator_products)}(
            captured,values,upstream,freeze_recipe_value(derivation),hamiltonian,operators,operator_products)
    end
    # Attach assignments to an existing capture without recapturing its tree.
    function ResolvedRecipe(source::ResolvedRecipe;hamiltonian=source.hamiltonian,
        operators=source.operators,operator_products=source.operator_products)
        validate_recipe_assignments(hamiltonian,operators,operator_products)
        return new{typeof(source.parameters),typeof(source.inputs),typeof(operators),typeof(operator_products)}(
            source.definition,source.parameters,source.inputs,source.derivation,
            hamiltonian,operators,operator_products)
    end
end

function validate_recipe_assignments(hamiltonian,operators,products)
    all(isnothing,(hamiltonian,operators,products)) && return nothing
    hamiltonian isa DeviceExpr && operators isa AbstractDict && products isa AbstractDict ||
        throw(ArgumentError("recipe assignments require a symbolic Hamiltonian, operators, and complete operator products together"))
    return nothing
end

# Upstream stages intentionally own mutable numerical arrays. Capture only their
# ordered alias links here; the generic metadata snapshot rules remain strict.
function resolved_recipe_inputs(inputs::AbstractVector)
    all(input -> input isa Pair && first(input) isa Symbol && last(input) isa ResolvedRecipe,inputs) ||
        throw(ArgumentError("resolved recipe inputs must be alias => ResolvedRecipe pairs"))
    allunique(first.(inputs)) || throw(ArgumentError("resolved recipe input aliases must be unique"))
    inputs isa RecipeVector{Pair{Symbol,ResolvedRecipe}} && return inputs
    return RecipeVector{Pair{Symbol,ResolvedRecipe}}(inputs)
end
