# Devices

Collect physical declarations and reusable working definitions on one
`QuantumDevice`. Start with [components](components.md) and [recipes](recipes.md).
Registration edits the device registry; it does not build a numerical model or
save a file.

## Register components and a model definition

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

```mermaid
flowchart TD
    accTitle: Register a working gate or detach a copy
    accDescr: add_gate! registers a QuantumGate and changes its embedded model recipe to a registered name. detach returns an independent embedded gate without removing the registered gate.
    embedded["QuantumGate<br/>embedded Recipe"] -->|"add_gate!(device, gate)"| registry["device.gates registry<br/>named model Recipe"]
    registry -->|"get_gate(device, name)"| registered["Registered working gate"]
    registered -->|"detach(device, gate)"| copy["Independent QuantumGate<br/>embedded Recipe"]
```

`add_gate!` changes both registration and the supplied working gate's model
reference. `get_gate` returns that working gate. `detach` returns a copy and
leaves the registry entry in place. Prepared gates and historical calibration
captures retain their own contexts; registration does not refresh them.

For filesystem persistence, continue to [saving and loading](persistence.md).
