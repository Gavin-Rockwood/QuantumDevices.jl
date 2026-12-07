# Register, share and detach working gates

Keep working gates on a device, then detach a copy with an embedded model
recipe. Start with [gate recipes](gate_recipes.md). These operations perform no
model build, calibration or evolution.

Run cells 1–2 in order, then use either independent branch. This standalone
workflow is an alternative to the executable example below; both start with
a fresh device. Registration changes the supplied gate’s model reference.
Retrieval returns that gate; detachment embeds a copy and leaves its entry in place.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Construct an embedded working gate</h3>
```

```julia
using QuantumDevices

device = QuantumDevice(
    :gate_library)
q = add_component!(
    device,
    make_qubit(:q;
        frequency=1.0))
model_recipe = Recipe(
    device, [q]; name=:idle)
gate = QuantumGate(
    :idle_half,
    GateRecipe(model_recipe;
        duration=0.5))
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Register the working gate</h3>
```

```julia
add_gate!(
    device, (:idle, :half),
    gate)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<div class="qd-code-flow__branches">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Retrieve the same working gate</h3>
```

```julia
registered = get_gate(
    device, (:idle, :half))
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Detach an independent copy</h3>
```

```julia
independent = detach(
    device, gate)
```

```@raw html
</section>
```

```@raw html
</div>
```

```@raw html
</div>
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
