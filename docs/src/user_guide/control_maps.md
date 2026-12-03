# Voltage controls and static maps

After [preparing a gate](gate_recipes.md), drive a flux-tunable component with a
waveform specified in volts. A static map converts volts to absolute normalized
flux `Phi/Phi0`; the Hamiltonian then evaluates its nonlinear flux dependence.

```mermaid
flowchart TD
    accTitle: Convert voltage controls to a physical Hamiltonian
    accDescr: Put a voltage pulse and ControlInput in a Control, build its GateRecipe with a captured static map, and compile the PreparedGate to a Hamiltonian whose runtime evaluation converts voltage to flux.
    pulse["Pulse + ControlInput"] --> control["Control(name, input, pulse)"]
    control --> gate["GateRecipe<br/>Recipe captures registered map"]
    gate --> prepared["build(device, gate)<br/>PreparedGate"]
    prepared --> H["make_hamiltonian(prepared)<br/>QobjEvo"]
    H --> value["H(params, t)<br/>voltage → absolute flux → matrix"]
```

## Prepare a voltage-defined gate

This complete example inspects `H(t)` at 0.5 ns with a runtime pulse amplitude of
0.15 V. It builds a model but does not evolve it.

```@example control_maps
using QuantumDevices

q = make_flux_tunable_transmon(:q, 0.25, 12.0; dimension=15, flux=0.1)
device = QuantumDevice(:experiment)
add_component!(device, q)
map = AffineControlMap(:q_line; input=:voltage, output=q.variables["flux"],
    gain=0.4, offset=0.02)
add_control_map!(device, map)
recipe = Recipe(device, [q]; states=Dict(:q=>0:2))
voltage = Pulse(Gaussian(0.2; duration=1.0); amplitude=0.1, offset=0.2)
gate = GateRecipe(recipe; controls=[Control(:bias, ControlInput(:q_line, :voltage), voltage)])
prepared = build(device, gate)
H = make_hamiltonian(prepared; free_parameters=["bias/amplitude"])
H(Dict("bias/amplitude"=>0.15), 0.5)
```

- `gain=0.4`: normalized flux per volt; `offset=0.02`: absolute flux offset.
- Pulse `amplitude` and `offset` are volts. Their baseline is independent of the
  model's reference flux.
- `free_parameters=["bias/amplitude"]`: expose the pulse amplitude at runtime.

The displayed matrix is a frequency-unit Hamiltonian, not a measured transition
or a propagated gate. See [units](../explanations/conventions.md#Hamiltonian-units).

### Capture and select maps

- `control_maps=:auto` captures eligible registry maps whose complete output axes
  belong to selected components.
- `control_maps=[map]` or `[:registered_name]` adds or overrides selected maps.
- An empty selection inherits upstream maps without registry additions.
- Edit `draft(upstream).control_maps` to attach a map at the same endpoint;
  `Recipe(device, upstream; ...)` instead creates a downstream node.

Upstream snapshots keep their calibration; registry replacement affects later
recipes. Captured maps appear at `model.control_maps`, not as physical defaults or
optimization paths. A gate's endpoint map governs compatible model reuse.

### Require physical voltages

Offsets in every mapped pulse, including nested sequences, must be explicit finite
real voltages. Known complex envelopes (DRAG, complex interpolation samples, or
complex segment scales) require a carrier, whose mixer produces a real voltage.
Custom envelope callbacks must return finite real values over the intended
waveform domain; this is a caller contract, not a continuous runtime check.
Sampled diagnostics can reveal violations at their supplied times.
Outside its active window the pulse's numeric voltage offset still
passes through the map. It need not reproduce the reference model flux.
`check_endpoints(prepared)` checks physical outputs against reference values.

### Include crosstalk

- `inputs` and `outputs` set the axis order; `response` is the voltage-to-flux
  matrix and `offset` is the output flux vector.
- Rectangular/singular maps support forward evaluation. Supply one control per
  input, using a constant pulse to hold an input fixed.
- Selected maps cannot overlap physical outputs with each other or direct
  controls. Alternative maps may coexist until selected.

This standalone example evaluates two voltage inputs without building a model:

```@example control_map_crosstalk
using QuantumDevices
q1 = make_flux_tunable_transmon(:q1, 0.25, 12.0; dimension=15)
q2 = make_flux_tunable_transmon(:q2, 0.25, 12.0; dimension=15)
map = AffineControlMap(:cross; inputs=(:left, :right),
    outputs=(q1.variables["flux"], q2.variables["flux"]),
    response=[0.4 0.03; -0.02 0.5], offset=[0.02, 0.01])
map_values(map, (0.1, 0.2)) # Ordered absolute flux tuple
```

The tuple is approximately `(0.066, 0.108)` in normalized flux, in the declared
output order. These are absolute physical setpoints, not voltage corrections.

### Check domains

- `input_bounds` and `output_bounds`: ordered `(lower, upper)` pairs; the scalar
  constructor accepts one pair. They declare domains without clipping values.
- `map_values` evaluates without enforcing affine bounds.
- `check_control_map(map, voltages)` checks one point and errors on failure.
- `control_map_diagnostics(gate, model; times, params=nothing)` reports sampled
  values and domain failures; finite samples do not guarantee continuous bounds.

## Measured frequency to flux

Use the measured transition in the selected recipe model, including its coupled
components and approximation. The measurement callback explicitly selects the
transition and returns `E/h` frequency units, matching the experimental curve.
For time in ns, frequencies are GHz.

Illustrative continuation for an existing coupled `response_recipe`, its `device`
and `q1`, and measured `frequency_of_voltage` data. Preparation can perform many
model builds; run it deliberately after choosing the measured transition.

```julia
map = flux_map_from_frequency(device, response_recipe, frequency_of_voltage;
    name=:q_line, input=:voltage, parameter=q1.variables["flux"],
    measure=m -> m.energies((1,0,0)) - m.energies((0,0,0)),
    flux_interval=(0.0, 0.4), voltage_range=(-0.2, 0.8),
    frequency_tolerance=1e-4, measurement_label="q1 transition")
recipe = draft(response_recipe)
recipe.control_maps[map.name] = map
```

`frequency_of_voltage` can be a callable or ordered `(voltage, frequency)` samples.
Preparation builds the existing recipe at scanned physical flux values, holding
all other resolved physical references fixed. Choose an explicit sign/period and
strictly monotonic response branch. Constant or nonmonotonic physical response
and out-of-range measured frequencies error. A physical response span no larger
than `frequency_tolerance` is unresolved and also errors. Sweet-spot endpoints are permitted;
large `map.derivation.diagnostics.inverse_sensitivity` indicates poorly conditioned
flux inference. The measured voltage response itself can be nonmonotonic.
Applying one experimental curve to different model recipes produces distinct
effective maps for those approximations.

- `flux_interval`: one explicit sign/period and strictly monotonic model branch.
- `voltage_range`: support covering the intended waveform and candidate values.
- `frequency_tolerance`: sampled residual tolerance in GHz when time is ns.
- `flux_samples`, `voltage_samples`, `max_refinements`: sampling/refinement budget;
  exhausting it before reaching tolerance errors.

Held-out voltage midpoints use actual model measurements. Diagnostics bound neither
continuous frequency error nor inferred flux error. The internal explicit-response
table helper checks interpolation consistency alone without a numerical callback.

The returned scalar `TabulatedControlMap` uses piecewise-linear interpolation.
It stores pure knots and captured map-free physical preparation provenance in
`.derivation`; arbitrary experimental and measurement callables are not needed on
reload. A descriptive label does not recreate an arbitrary callback or promise
regeneration. No model build, inversion, or root finding occurs during evolution.

A manually prepared table uses the same forward path. This continues the first
voltage-gate example, where `q` is defined:

```julia
map = TabulatedControlMap(:q_line; input=:voltage, output=q.variables["flux"],
    voltage_knots=[-0.2, 0.0, 0.4], flux_knots=[0.02, 0.1, 0.3])
```

A table errors outside its voltage support (`extrapolation=:error`); choose support
covering waveform baselines and intended candidate ranges. No extrapolation or
clipping is available. Table knot crossings introduce slope changes. The solver
retains pulse timing stops; it does not root-find voltage-knot crossing times.
Check evolution tolerance convergence when these changes affect accuracy.

## Calibration and saving

Use existing pulse paths and links: `CalibrationProblem(prepared,
["bias/amplitude", "bias/delay", "bias/offset"], target; ...)`. Voltage parameters
remain ordinary scalar runtime parameters. Map coefficients stay fixed, and the
normal objective reuses the compiled Hamiltonian and pulse functions. Rebuild-only
envelope candidates also convert voltages before evaluating physical coefficients.
Accepted `result.recipe` retains its endpoint map snapshots.

`save_device` and `load_device` roundtrip affine/tabulated maps, measured derivation
data, mapped gates, and distinct registry/model/gate calibration snapshots. Folder
schema 2 reads schema 1 direct-only folders with empty map registries and empty
recipe maps. Native Julia struct checkpoints remain version-sensitive. Completed
builtin tables need no bundled executable calibration source. Custom static map
extensions need explicit compiler and IO support; a forward map does not imply an
inverse. Exact affine inverse waveform export is deferred.

Continue with [calibration](calibration.md) to fit pulse parameters, or
[persistence](persistence.md) to save the captured map and gate.
