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

```@docs
Recipe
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
build
states
stateindex
state
stateenergy
```

## Hamiltonians and runtime inputs

- `get_hamiltonian(device, recipe)` and `get_hamiltonian(model)` return the
  physical symbolic Hamiltonian.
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

- `recipe.parameters`, `model.parameters` and `model.recipe.parameters`: flat
  full-name-to-effective-value snapshots; unresolved recipe inputs are `missing`.
- `recipe.overrides`: editable symbolic assignments.
- `model.resolved_parameters`: immutable symbol-keyed build values.
- `device.parameters`: grouped value-and-location inventory.
