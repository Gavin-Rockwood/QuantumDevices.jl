# Components and models

Build a [model](../user_guide/models.md), then consult these contracts.
See [basis and unit conventions](../explanations/conventions.md).

## Component declarations

```@docs
Component
make_qubit
make_resonator
make_transmon
make_flux_tunable_transmon
apply_correction
component_algebra
```

## Device registration

```@docs
OperatorRegistry
get_operators
get_components
QuantumDevice
add_component!
add_interaction!
```

## Captured model definitions

Start with the [direct constructor guide](../user_guide/recipes.md) or
[Recipes with Macros](../user_guide/recipes_with_macros.md) for reusable definitions.
`@model_recipe` produces a callable `RawRecipe <: Recipe`; binding its component
roles produces a `PreparedRecipe`. `bake(device, prepared)` captures a
`BakedRecipe`, and `build(baked)` produces a `NumericalModel`. Device-first calls
return concrete recipes. Both explicit-return and ordered `@step` syntax support
this lifecycle.

```@docs
Recipe
RawRecipe
@model_recipe
PreparedRecipe
materialize_recipe
derive
replay_derivation
Leaf
Combine
Input
ResolvedRecipe
draft
graph
add_recipe!
replace_recipe!
```

## Numerical models and states

```@docs
NumericalModel
BakedRecipe
bake
build
states
stateindex
state
```

For tracked models, `model.labeling.diagnostics(key)` returns cumulative
continuity diagnostics for an occupation tuple. Models from `build(baked)` also
provide `model.labeling.accuracy.phases(key)` with `baking` and `evaluation`
diagnostics. An absent phase is `nothing`. The phase counts can overlap.
See [tracking diagnostics](../user_guide/tracking.md#Fresh-and-baked-model-diagnostics)
and the [executable comparison](../user_guide/recipes_with_macros.md#Compare-label-diagnostics-across-builds).

## Hamiltonians and runtime inputs

- `get_hamiltonian(device, recipe)` derives the effective symbolic Hamiltonian.
  `get_hamiltonian(model)` and `get_hamiltonian(model.recipe)` read
  `model.recipe.hamiltonian`. The resolved
  recipe stores the corresponding `operators` and `operator_products` in
  the model's basis. See
  [mixed recipes](../user_guide/recipes.md#Mix-symbolic-and-numerical-steps)
  for the order of approximation and state selection.
- `model.H` is the stored numerical reference. Use `make_hamiltonian` to copy,
  compile, scale or shift a numerical Hamiltonian; it returns `QuantumObject`
  or `QobjEvo` for model, prepared-gate and model-plus-gate overloads.
- `remove_vacuum=true` subtracts the fixed reference all-zero occupation energy
  times identity, before `scalar` scaling. Untracked models use the lowest
  reference eigenenergy; tracked reductions without a vacuum label throw.
- This shift changes the global energy origin. It does not compute an
  instantaneous ground state or apply a reference-Hamiltonian inverse.
  Stored `model.H` and caches remain unchanged; evolution/calibration defaults
  retain physical phases.

Select free inputs by symbolic variables or full names from `model.variables`,
for example `make_hamiltonian(model, ["flux_q1", "flux_c"])`.

- String selectors read `p["flux_q1"]`; symbolic selectors read `p[flux_q1]`.
- Mixed selectors are supported. Select each input once, including its aliases.
- `auto_time_dependence=true`: runtime dictionary entries are functions of time.
- `auto_time_dependence=false`: entries are numerical values.
- Gate pulse-path selectors retain their existing meaning.

## Parameter views

- `recipe.parameters`: read-only effective-value snapshot; unresolved inputs are
  `missing`. `recipe.overrides` holds explicit editable symbolic assignments.
- `model.parameters` and `model.recipe.parameters`: read-only captured numerical
  values. Keys and iteration preserve atomic `Symbolics.Num` identities.
- Parameter snapshots also accept exact full string names and their `Symbol`
  forms; ambiguous names throw and short aliases are not guessed. `copy` returns
  a mutable identity-keyed dictionary.
- `device.parameters`: grouped value-and-location inventory across contexts.
- Component `.parameters` tables retain their local string aliases.
