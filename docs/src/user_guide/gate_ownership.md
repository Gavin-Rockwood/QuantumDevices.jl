# Register, share and detach working gates

Keep working gates on a device, then detach a copy with an embedded model
recipe. Start with [gate recipes](gate_recipes.md). These operations perform no
model build, calibration or evolution.

```mermaid
flowchart TD
    accTitle: Register or detach a working gate
    accDescr: Register an embedded gate under a device model name, then detach an independent copy without removing the original.
    embedded["Embedded working gate"] -->|add_gate!| named["Registered gate"]
    named -->|detach| copy["Independent embedded copy"]
```

## Register a working definition

```@example gate_ownership
using QuantumDevices
device = QuantumDevice(:gate_library)
q = add_component!(device, make_qubit(:q; frequency=1.0))
model_recipe = Recipe(device, [q]; name=:idle)
gate = QuantumGate(:idle_half, GateRecipe(model_recipe; duration=0.5))
add_gate!(device, (:idle, :half), gate)
model_name = gate.recipe.model_recipe
@assert model_name isa Symbol
@assert get_gate(device, (:idle, :half)) === gate
model_name
```

The result is `:idle`. Registration captured the model in `device.recipes` and
changed the supplied gate to reference that name. The repository path
`(:idle, :half)` is independent of the gate name `:idle_half`.

## Share the model and detach a copy

Continue the example to register a second gate and detach the first:

```@example gate_ownership
other = QuantumGate(:idle_full, GateRecipe(model_recipe; duration=1.0))
add_gate!(device, other)
@assert other.recipe.model_recipe == model_name
independent = detach(device, gate)
@assert independent.recipe.model_recipe isa Recipe
@assert get_gate(device, (:idle, :half)) === gate
independent.recipe.duration
```

The detached gate still lasts half a ns; both registry entries remain. Its
controls, metadata, calibration and artifacts are independent copies. Callable
bindings retain ordinary identity; closure-held mutable state is not frozen.

## Registration and naming rules

- `add_gate!(device, gate)` uses `gate.name`. Explicit paths are Symbols or
  nonempty tuples of Symbols; duplicate insertion errors.
- Embedded model recipes reuse an equivalent definition, otherwise their name
  is registered. An incompatible definition at that name is an error.
- A named model recipe must already exist on the device.
- Gate-only overrides become added-term defaults so drives can share an idle model.
- `replace_gate!` replaces an existing gate leaf using the same sharing rules.
- `detach` also accepts a `GateRecipe`, model `Recipe` or registered recipe name.
  It returns a copy and leaves the source and device unchanged.

Fingerprint checks:

- Read-only `.hash` is a process-local semantic filter excluding names/scopes,
  not a persistent identifier or proof of equivalence.
- Registration follows matches with full comparison. Draft edits refresh the
  hash; custom functions compare by identity without execution.

## Move a registry entry

This continuation moves the original entry without renaming its gate:

```@example gate_ownership
move_gate!(device, (:idle, :half), (:reference, :half))
@assert get_gate(device, (:reference, :half)) === gate
gate.name
```

The name remains `:idle_half`. Moving preserves gate identity and calibration;
it performs no filesystem IO.

Registered names resolve the device's current definition; prepared gates and
historical calibrations keep independent captures. Definition sharing does not
cache builds or merge tensor inputs, and detaching does not fix a stale model.
See [model reuse](../explanations/model_reuse.md).

Continue to [save and load bundles](persistence.md).
