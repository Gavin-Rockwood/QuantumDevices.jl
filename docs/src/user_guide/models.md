# [Numerical models and truncation](@id Coupled-models-and-truncation)

Build a coupled Hamiltonian with a chosen retained-state count.
Start with [model recipes](recipes.md); this example produces a
four-dimensional qubit–resonator model.

You can also declare a reusable `RawRecipe` with
[Recipes with Macros](recipes_with_macros.md). Bind components to get a
`PreparedRecipe`, call `bake(device, prepared)` to capture projection frames, then
use `build(baked)` to produce the numerical model.

## Build a qubit–resonator model

```@example models
using QuantumDevices
qdevice = QuantumDevice(:coupled)
q = add_component!(qdevice, make_qubit(:q; frequency=1.0))
r = add_component!(qdevice, make_resonator(:r; frequency=2.0, dimension=3))
recipe = Recipe(qdevice, [q,r]; states=Dict(q=>0:1,r=>0:1), dressing=false)
add_interaction!(recipe, Interaction(:coupling,
    0.01 * recipe.inputs.q.operators.x *
    (recipe.inputs.r.operators.a + recipe.inputs.r.operators.a')))
model = build(qdevice, recipe)
@assert size(model.H) == (4,4)
size(model.H)
```

The output is `(4, 4)` in qubit-then-resonator tensor order. Frequencies are GHz
and compatible times are ns; two states are retained from each input, although
the resonator construction cutoff is three.

The [recipe guide](recipes.md) explains retained states, construction cutoffs,
composition and captured definitions. Here, `build` turns those choices into
numerical operators and eigenstates.

## Construction coordinates

- `H`, operators, complete cached products and states share construction
  coordinates. Diagonalization supplies energies/labels without rotating operators.
- `model.H` stores the build reference with default Hermiticity cleanup.
  `make_hamiltonian(model)` returns an independent copy; custom scaling/cleanup
  compiles raw cached products.
- Mutating operator/cache arrays updates neither stored H nor its eigensystem.
  Rebuild for new physics; no duplicate diagonalizing unitary is stored.
- `state(model, key)` returns a physical eigenvector; `stateindex` returns its
  zero-based energy-order index.
- Explicit downstream selections project onto upstream eigenvectors, defining a
  new construction basis. Pure reductions are naturally diagonal; builds still
  compute spectra and labels eagerly.

Complete operator words multiply before projection; squaring a projected charge
operator can give a different answer. See [projection](../explanations/projection.md).

## Model properties

- `recipe` holds the resolved definition, parameters and operator assignments.
  Each entry in `model.recipe.inputs` pairs an input name with its resolved
  recipe in that input's own basis.
- `model.hamiltonian`, `model.operators` and `model.operator_products` refer
  to the corresponding fields on `model.recipe`. This works for numerical
  steps and [symbolic procedures](recipes.md#Mix-symbolic-and-numerical-steps).
- `parameters`: flat read snapshot of resolved input values.
- `H`, `hamiltonian`: numerical reference and symbolic Hamiltonian.
- `operators`: projected operators in the model's coordinates.
- `states`, `energies`: labeled eigenvectors and frequency-unit energies; call
  `model.states(key)` or `model.energies(key)` with a complete zero-based
  occupation tuple in `model.eigensystem.components` order.
- `state`, `stateindex`: physical-label state and zero-based energy-rank accessors.
- `spectrum`: energy-array compatibility alias for `energies`.

Continue the example to inspect numerical energies:

```@example models
@assert length(model.spectrum) == length(model.states)
collect(model.spectrum)
```

Use `make_hamiltonian(model, [parameter])` for fixed-basis runtime coefficients,
or `scalar=2pi` for direct angular-frequency solvers. Built-in evolution converts
units itself; see [conventions](../explanations/conventions.md).

## Changing inputs

Continue the example to rebuild at qubit frequency 1.1 GHz:

```@example models
updated = build(qdevice, recipe; parameters=Dict(q.variables["ν"]=>1.1))
@assert model.parameters[q.variables["ν"]] == 1.0
@assert updated.parameters[q.variables["ν"]] == 1.1
collect(updated.spectrum)
```

The new spectrum reflects the changed operating point; the original keeps 1.0 GHz.
Rebuild gate contexts deliberately after definition changes: registered gates use
named definitions, while prepared gates capture independent model contexts.

## Follow a small avoided crossing

Continue the same example to sweep through the resonator frequency. The plot
shows energy-ordered single-excitation branches, not continuous physical identities.

```@example models
using CairoMakie
frequencies = range(1.8,2.2;length=11)
spectra = [collect(build(qdevice,recipe;parameters=Dict(q.variables["ν"]=>ν)).spectrum)
    for ν in frequencies]
fig = Figure(size=(700,320))
ax = Axis(fig[1,1];xlabel="Qubit frequency",ylabel="Energy above ground")
for row in 2:3
    lines!(ax,frequencies,[E[row]-E[1] for E in spectra];label="Energy branch $(row-1)")
end
axislegend(ax; position=:lt)
fig
```

Inspect interaction-ramp labels and [tracking diagnostics](tracking.md) near
crossings; increase cutoffs/sampling around small gaps.

Next, [prepare controls](gate_recipes.md), follow the
[coupled-model tutorial](../tutorials/coupled_models.md), or study
[model reuse](../explanations/model_reuse.md). The full
[transmon–resonator tutorial](../tutorials/transmon_resonator_control.md) adds driving.
