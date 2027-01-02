# Symbolics and evaluation

Start with the [worked transmon derivation](../user_guide/symbolics.md).

Scalar variables and expressions use Symbolics.jl directly. `op` creates a
canonical SymbolicQuantumTheory expression with an operator identity scoped
to its owner. Physical parameters take finite real values. Coefficients and
operator matrices can be complex.

## Symbolic procedures and recipes

Import `SymbolicQuantumTheory as SQT` and use `SQT.@procedure` to define
the algebraic steps. QuantumDevices exports `@model_recipe` for ordering those
steps with numerical selection and composition.

| Call | Result |
| --- | --- |
| `component_algebra(q)` | An SQT algebra with the component's physical operator names |
| `Recipe(device, [q], procedure; bindings=(;))` | A declaration with ordered algebra arguments and explicit external bindings |
| `Recipe(upstream, procedure)` | A symbolic continuation in the input basis when no selection or interaction is added |
| `derive(device, recipe)` | Symbolic input, output, history, expanded formula and child results, with no matrix generation |
| `build(device, recipe)` | A numerical model with the resolved expression and operator assignments on `model.recipe` |
| `replay_derivation(model; path=())` | A fresh result and structural and environment comparisons for one captured step |

See [recipe constructors and derivation](models.md#Captured-model-definitions)
for the full signatures. Use `mode=:analysis` to inspect a change of
representation that lacks numerical assignments. A numerical build requires
the default `mode=:same_basis`.

## Expressions and direct evaluation

```@docs
component_parameters
component_operators
Interaction
Sym
OperatorRef
op
val
evaluate
latex
```

## Hamiltonian access and compilation

`evaluate` forms products from the supplied matrices. For a retained basis,
`make_hamiltonian` uses the model's stored reference or its complete projected
products. The [operator assignment example](../user_guide/symbolics.md#Inspect-the-resolved-operator-assignments)
shows why separately projected factors can give a different result.

```@docs
make_hamiltonian
get_hamiltonian
```
