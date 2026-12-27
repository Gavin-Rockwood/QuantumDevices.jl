"""An ephemeral numerical model backed by its resolved recipe's operator assignments.

`H` is the reference Hamiltonian assembled and cleaned once at build. The recipe
owns the symbolic `hamiltonian`, public `operators`, and complete
`operator_products`; model properties alias those same objects. Every upstream
recipe retains its own assignments in its own coordinates. Numerical arrays and
QuantumObjects keep ordinary mutability.
"""
struct NumericalModel{D <: DressedStates, R <: ResolvedRecipe}
    recipe::R
    H::QuantumObject
    eigensystem::D
    owners::Set{Symbol}
    function NumericalModel(recipe::ResolvedRecipe,H,eigensystem::D,owners) where {D <: DressedStates}
        isnothing(recipe.hamiltonian) && throw(ArgumentError(
            "numerical model requires operator assignments on its resolved recipe"))
        return new{D,typeof(recipe)}(recipe,H,eigensystem,owners)
    end
end

# Retain the existing constructor used by numerical fixtures and historical IO.
# The cheap capture shares each assignment object without copying its cache.
function NumericalModel(recipe::ResolvedRecipe,H::QuantumObject,eigensystem::DressedStates,
    operators::AbstractDict,hamiltonian::DeviceExpr,owners::Set{Symbol},operator_products::AbstractDict)
    assigned = ResolvedRecipe(recipe;hamiltonian,operators,operator_products)
    return NumericalModel(assigned,H,eigensystem,owners)
end
