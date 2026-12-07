# Devices

Collect physical declarations and reusable working definitions on one
`QuantumDevice`. Start with [components](components.md) and [recipes](recipes.md).
Registration edits the device registry; it does not build a numerical model or
save a file.

## Register components and a model definition

Run these cells in order as a standalone workflow. They are an alternative
view of the executable example below; start with a fresh device rather than
registering the same name twice. The result is a captured definition, without
matrix construction or file IO.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Register the physical declaration</h3>
```

```julia
using QuantumDevices

device = QuantumDevice(
    :device_library)
q = add_component!(
    device,
    make_qubit(:q;
        frequency=1.0))
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Capture and register a model definition</h3>
```

```julia
model_recipe = Recipe(
    device, [q]; name=:idle)
saved = add_recipe!(
    device, model_recipe)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>3. Retrieve the registered definition</h3>
```

```julia
registered =
    device.recipes[:idle]
```

```@raw html
</section>
```

```@raw html
</div>
```

The executable version also checks registry ownership:

```@example devices
using QuantumDevices
device = QuantumDevice(:device_library)
q = add_component!(device, make_qubit(:q; frequency=1.0))
model_recipe = Recipe(device, [q]; name=:idle)
saved = add_recipe!(device, model_recipe)
@assert device.components[:q] === q
@assert device.recipes[:idle] === saved
saved.name
```

The output is `:idle`. The device now holds the physical qubit declaration and
a captured model definition; no Hamiltonian has been built.

- `add_component!` validates ownership and parameters and returns the component.
- `add_interaction!(device, interaction)` registers physical couplings. Recipes
  opt into those couplings with `interactions=:auto` or explicit terms.
- `add_recipe!(device, recipe)` captures under its name and reuses equivalent
  content. An explicit name must be unused; use `replace_recipe!` for replacement.
- `device.variables`, `device.parameters` and `device.defaults` provide read
  snapshots for [parameter inspection](parameters.md#Inspecting-device-inputs).

## Register and detach gates

[Register, share and detach working gates](gate_ownership.md) gives the complete
procedure for adding a `QuantumGate`, sharing its model recipe, moving entries
and obtaining an independent copy.


`add_gate!` changes both registration and the supplied working gate's model
reference. `get_gate` returns that working gate. `detach` returns a copy and
leaves the registry entry in place. Prepared gates and historical calibration
captures retain their own contexts; registration does not refresh them.

For filesystem persistence, continue to [saving and loading](persistence.md).
