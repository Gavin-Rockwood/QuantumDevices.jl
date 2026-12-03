# Build coupled models

After the [first rotation](../getting_started/quickstart.md), build a coupled
transmon pair, then retain three pair eigenstates and combine them with a third
transmon. The final model has six states. Familiarity with
[construction and retained bases](../explanations/projection.md) is useful.

## [Build and compose recipes](@id Build-and-compose-recipes)

A `Recipe` defines a model without generating operators or diagonalizing it.
Register the physical components, then select the initial generator dimensions
and the zero-based eigenstates to retain.

```@example coupled_models
using QuantumDevices
import Symbolics
using QuantumToolbox

device = QuantumDevice(:three_transmons)
q1 = add_component!(device, make_transmon(:q1, 0.27, 17.0))
q2 = add_component!(device, make_transmon(:q2, 0.29, 19.0))
q3 = add_component!(device, make_transmon(:q3, 0.25, 16.0; dimension=9))
pair = Recipe(device, [q1, q2];
    initial_dims=Dict(q1 => 9, q2 => 9),
    states=Dict(q1 => 0:1, q2 => 0:1),
    interactions=[Interaction(:coupling12,
        0.02 * q1.operators["charge"] * q2.operators["charge"])])
```

`interactions` copies the supplied terms and binds physical operators to the
selected inputs. Each operator must belong to a selected component and be exposed
by it. To select registered device interactions, use `interactions=:auto`:

Continue the preceding setup to register the same physical coupling separately:

```@example coupled_models
add_interaction!(device, Interaction(:registered12,
    0.02 * q1.operators["charge"] * q2.operators["charge"]))
automatic_pair = Recipe(device, [q1, q2]; interactions=:auto)
```

Automatic selection includes registered terms that span at least two immediate
inputs, with every participating component selected.

- Internal grouped-input terms belong upstream, avoiding duplicate couplings.
- Selection is captured in sorted name order; later registrations do not change it.
- The default selects no interactions. Collections accept objects, not names.

An explicit input consumes an existing recipe. Its alias selects grouped
energy states; uncovered components become automatic inputs.

- Explicit aliases come first in tensor order, then uncovered components in order.
- Grouped operators use `operators.component.operator`.
- Add later terms with the recipe's scoped input operators, as below.

Continue with the same device and pair recipe:

```@example coupled_models
target = Recipe(device, [q1, q2, q3];
    inputs=(pair=pair,),
    states=Dict(:pair => 0:2, q3 => 0:1))
add_interaction!(target, Interaction(:coupling23,
    0.015 * target.inputs.pair.operators.q2.charge *
        target.inputs.q3.operators.charge))
model = build(device, target)
@assert length(model.spectrum) == 6
@assert all(operator -> operator isa QuantumObject, values(model.operators))
H = make_hamiltonian(model)
(length(model.spectrum), collect(model.spectrum) .- first(model.spectrum))
```

The output reports six states and their transition frequencies relative to the
lowest energy, in GHz. Three retained pair states times two third-transmon states
give six coordinates; coupling shifts their energies. This is a truncation choice,
not a convergence check: increase retained selections and compare the transitions
relevant to your calculation before relying on them.

Only recipes you want to look up by name need registration:

Continue from the built model:

```@example coupled_models
add_recipe!(device, :target, target)
rebuilt = build(device, :target; parameters=Dict(q3.variables["EJ"] => 17.0))
```

## Choose dimensions and units

- `initial_dims`: construction dimensions for automatic component inputs.
- `states`: component keys for automatic inputs; alias symbols for explicit ones.
  Indices are zero-based eigenstate selections; omission keeps all states.
- `max_dimension`: tensor dimension limit, default 1000; zero disables it.

`Recipe` is the public construction interface. `Leaf`, `Combine` and `Input`
remain lower-level compatibility interfaces.

Hamiltonians use `E/h`: GHz with ns. `make_hamiltonian(model)` returns a static
QuantumToolbox operator in the fixed model construction basis.

- `make_hamiltonian(model, [parameter])` returns a `QobjEvo`, reading runtime
  functions from `p[parameter](t)`; an empty collection stays static.
- `auto_time_dependence=false` uses scalar runtime values instead.
- `scalar=2pi` supplies angular units for direct QuantumToolbox solvers.
  Built-in `evolve` already applies that conversion.

Built models also expose [physical state labels](../user_guide/state_labeling.md)
that follow an interaction ramp while keeping spectra and selections energy-ordered.

Registration captures upstream names, selections, parameter overrides, and local
interactions as an immutable recipe tree. Build an editable trial from a saved
definition:

Continue the registered-recipe example to make an editable trial:

```@example coupled_models
trial = draft(device.recipes[:target])
trial.overrides[q3.variables["EJ"]] = 18.0
trial_model = build(device, trial)
add_recipe!(device, :trial, trial)
replace_recipe!(device, :target, trial)
```

A replacement captures a new tree. Existing saved dependencies and model provenance
retain their earlier definitions. Model resolved parameters are immutable snapshot
values. Device components remain device-owned. Arbitrary callables, including
generator closures, can capture mutable external state outside this boundary.

Continue with [physical gate recipes](../user_guide/gate_recipes.md) to add
controls, or [model construction](../user_guide/models.md) for selection options.
