# Parameter values and pulse updates

Rebuild at a new operating point or edit a pulse through a physical path.
Start with [model construction](models.md); this complete example changes a
transmon's charging energy in GHz while preserving its idle declaration.

## Set a physical operating point

```@example physical_parameters
using QuantumDevices
device = QuantumDevice(:operating_point)
q = add_component!(device, make_transmon(:q, 0.25, 18))
recipe = Recipe(device, [q]; states=Dict(q=>0:2),
    parameters=Dict(q.variables["EC"]=>0.26))
model = build(device, recipe; parameters=Dict(q.variables["EC"]=>0.27))
@assert model.parameters[q.variables["EC"]] == 0.27
@assert q.parameters["EC"] == 0.25
model.parameters[q.variables["EC"]]
```

The model uses 0.27 GHz; the component keeps its 0.25-GHz idle value.
A new build updates its spectrum/basis, leaving earlier numerical models intact.

Assignment rules:

- Build overrides take precedence over downstream recipe assignments, upstream
  recipes and captured idle defaults, in that order.
- Override keys are atomic Symbolics variables; component-local maps use strings.
  Values are finite real numbers, with consistent shared idle and upstream values.
  Use [two real inputs](symbolics.md#Represent-a-complex-drive-with-two-real-inputs)
  for a complex coupling.
- Default component suffixes distinguish identical aliases; explicit suffixes or
  `subscript=nothing` can share identities. See [symbolic identities](symbolics.md).
- `make_hamiltonian(model, [variable])` reads `p[variable](t)`;
  `auto_time_dependence=false` reads `p[variable]` in a fixed basis.
- After a [symbolic approximation](recipes.md#Mix-symbolic-and-numerical-steps),
  the original declarations remain visible in the recipe. A runtime input
  must still appear in the effective Hamiltonian or an added gate term.
  A name introduced by `parameterize` stands for its defining formula.
- Controls target the actual variable. The default `relative=true` adds its
  captured reference value once to the whole numeric waveform. Explicit
  `relative=false` replaces its complete value. A numeric `relative` supplies an
  additive baseline; an atomic parameter or its exact full String/Symbol name
  selects a baseline through the captured model's `.parameters` lookup. See
  [baseline choices](gate_recipes.md#Choose-an-explicit-or-parameter-baseline).

## Editing saved recipes

Continue the example: register a capture, draft an independent tree and change EC.

```@example physical_parameters
add_recipe!(device, :saved, recipe)
saved = device.recipes[:saved]
trial = draft(saved)
trial.overrides[q.variables["EC"]] = 0.28
candidate = build(device,trial)
@assert model.parameters[q.variables["EC"]] == 0.27
candidate.parameters[q.variables["EC"]]
```

The candidate uses 0.28 GHz while the earlier model keeps 0.27 GHz.
Captures preserve aliases/maps/identities, excluding external mutable closure
state. See [registration and detachment](gate_ownership.md).

## Pulse paths

This standalone example changes amplitude without changing the original pulse:

```@example parameters
using QuantumDevices
pulse = Pulse(Gaussian(; duration=1.0, sigma=0.1); amplitude=0.2)
updated = setpath(pulse,"amplitude",0.4)
@assert getpath(updated,"amplitude") == 0.4
@assert pulse.amplitude == 0.2
parameters(updated)
```

- `parameters(pulse)`: cached flat `NamedTuple`, with keys such as
  `Symbol("amplitude")`, `Symbol("carrier/frequency")`, `Symbol("envelope/sigma")`.
- Gate controls prefix names, e.g. `"drive/amplitude"`; paths use `/` and
  one-based indices.
- `setpath` copies/rebuilds the edited path; unchanged branches may remain shared.
- `calibration_parameters`: selectable finite real fields as
  `path => (path, value)`. This structural interface differs from physical
  Symbolics parameter maps; see [calibration](calibration.md).

## Inspecting recipe and model inputs

- `recipe.parameters`: read-only effective-value snapshot, including `missing`
  for unresolved inputs. Explicit assignments belong in `recipe.overrides` on an
  editable draft; editing a mutable copy does not edit the definition.
- `model.parameters` and `model.recipe.parameters`: read-only captured build
  values, keyed and iterated by atomic `Symbolics.Num` identities.
- All these parameter views accept the actual variable, its exact full string
  name or `Symbol(string(variable))`. Ambiguous names throw; short component
  aliases such as `"EC"` are not inferred. `copy(view)` returns a mutable
  identity-keyed dictionary.
- `.variables`: full names mapped to actual variables.
- Conflicting values within one recipe root fail; `device.parameters` instead
  inventories the independent contexts described below.
- Recipe inputs capture component idle values; later component edits change no
  existing recipe.

## Inspecting device inputs

Continue the registered-transmon example to inspect every use of EC:

```@example physical_parameters
device.parameters[string(q.variables["EC"])]
```

- `device.variables`: fresh full-name → atomic-variable dictionary.
- `device.parameters`: matching names → value groups with `(source, path, node)`
  locations, identifying source category, repository and recipe-input paths.
- Unresolved uses group under `missing`; unused declarations have empty maps.
  Recipes, gates and supported histories contribute independently, with historical
  captures authoritative for their own values.
- Editing returned dictionaries/location vectors changes no device data.
- Gate-only values belong on an embedded model-recipe draft, preserving the shared
  base model. A runtime control does not supply a missing static reference value.

A standalone example declares a coupling default directly on an interaction:

```@example parameter_defaults
using QuantumDevices
import Symbolics
device = QuantumDevice(:coupling_defaults)
q1 = add_component!(device, make_qubit(:q1; frequency=1.0))
q2 = add_component!(device, make_qubit(:q2; frequency=1.2))
g = Symbolics.variable(:coupling_strength)
coupling = Interaction(:coupling,
    g * q1.operators["x"] * q2.operators["x"], Dict(g => 0.02))
add_interaction!(device, coupling)
device.defaults[string(g)]
```

The output is 0.02 GHz. `device.defaults` is a derived read snapshot of component
idle values and interaction defaults, separate from resolved usage inventory.

- Full-name keys map to concrete values or `missing`; conflicting declarations fail.
- Recipe construction captures available defaults by full symbolic name; later
  declaration edits change no existing recipe.
- Recipe/build assignments override captured defaults. To change a saved
  definition, edit a draft and deliberately register or replace it.

Next, [register working definitions](gate_ownership.md) or
[fit pulse coordinates](calibration.md).
