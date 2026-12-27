# Control maps

After [preparing a gate](gate_recipes.md), drive a flux-tunable component with a
waveform specified in volts. A static map converts volts to absolute normalized
flux `Phi/Phi0`; the Hamiltonian evaluates its nonlinear flux dependence.

## Prepare a voltage-defined gate

Run these cells in order in one Julia session. They construct a voltage-defined
gate and evaluate its Hamiltonian at 0.5 ns with a runtime amplitude of 0.15 V.
Frequencies are GHz and times are ns.

- Map `points` are voltages and `values` are absolute normalized flux samples.
  Linear interpolation converts each pulse voltage to flux.
- Pulse `amplitude=0.1` and `offset=0.2` are volts. The pulse offset supplies its
  baseline independently of the model's reference flux. Use `relative=false`
  for this full voltage waveform. Alternatively, set the pulse offset to zero and
  use `relative=0.2` to add a 0.2-V baseline. Mapped controls reject the default
  `relative=true` and parameter selectors because no input-voltage reference is
  captured by the physical model.
- `Recipe` captures eligible registered maps by default. `states=Dict(:q => 0:2)`
  retains the three lowest eigenstates after diagonalizing in the default
  101-state charge basis.
- `free_parameters=["bias/amplitude"]` exposes the voltage amplitude for runtime
  evaluation; `params` supplies 0.15 V below.

```@raw html
<div class="qd-control-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Device and map — convert volts to flux</h3>
```

```julia
using QuantumDevices

q = make_flux_tunable_transmon(
    :q, 0.25, 12.0;
    flux=0.1,
)
device = QuantumDevice(:experiment)
add_component!(device, q)
map = ControlMap(:q_line;
    input=:voltage,
    output=q.variables["flux"],
    points=[0.0, 0.2, 0.4],
    values=[0.02, 0.10, 0.18],
)
add_control_map!(device, map)
```

```@raw html
</section>
```

```@raw html
<div class="qd-control-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Recipe — capture the map and retained states</h3>
```

```julia
recipe = Recipe(device, [q];
    states=Dict(:q => 0:2),
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-control-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>3. Control — route a voltage pulse through the map</h3>
```

```julia
voltage = Pulse(
    Gaussian(0.2; duration=1.0);
    amplitude=0.1,
    offset=0.2,
)
control = Control(
    :bias,
    ControlInput(:q_line, :voltage),
    voltage;
    relative=false,
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-control-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>4. GateRecipe — combine model and control</h3>
```

```julia
gate = GateRecipe(recipe;
    controls=[control],
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-control-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>5. Prepare and compile — expose the runtime amplitude</h3>
```

```julia
prepared = build(device, gate)
H = make_hamiltonian(prepared;
    free_parameters=[
        "bias/amplitude",
    ],
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-control-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>6. Evaluate — apply the map inside the Hamiltonian</h3>
```

```julia
params = Dict(
    "bias/amplitude" => 0.15,
)
H_at_midpoint = H(params, 0.5)
```

```@raw html
</section>
```

```@raw html
</div>
```

`H_at_midpoint` is the Hamiltonian in `E/h` frequency units. See
[units](../explanations/conventions.md#Hamiltonian-units).

### Choose a response

Use measured voltage/flux samples as in the first cell, or supply an existing fit.
The following alternatives continue that setup, where `q` is defined; register
one chosen map before capturing the recipe.

- `points`, `values`: matching finite real vectors with at least two samples and
  strictly increasing voltages. `interpolation=:linear` and
  `extrapolation=:error` are the supported strategies.
- `PolynomialResponse`: coefficients in ascending order, from the constant term
  upward. It owns the coefficients; leave `parameters=nothing`.
- A scalar callable implements `f(voltage, parameters)` and returns one real flux.
  `parameters` is always passed, even when it is `nothing`.

```julia
polynomial_map = ControlMap(:q_line, PolynomialResponse([0.02, 0.4, 0.01]);
    input=:voltage, output=q.variables["flux"],
    input_bounds=(0.0, 0.4))

fitted_response(voltage, parameters) = parameters[1] + parameters[2] * voltage
fitted_map = ControlMap(:q_line, fitted_response;
    input=:voltage, output=q.variables["flux"], parameters=[0.02, 0.4],
    input_bounds=(0.0, 0.4))
map_values(fitted_map, (0.2,)) # (0.1,), an ordered absolute-flux tuple
```

These constructors consume a fit; they do not fit data or choose a polynomial
order. Numeric samples, coefficients and parameters are copied into read-only
owned storage. Functions must be pure and deterministic. Prefer named functions
or immutable callable structs; mutable captured state is rejected when detectable.
Keeping mutable globals out of a response remains the caller's responsibility.

`derivation=nothing` optionally records preparation provenance separately from
`metadata`. See the [API reference](../reference/gates.md#Static-voltage-control-maps)
for the full constructor contract.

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

- `inputs` and `outputs` set the axis order. A plural callable receives a
  read-only input vector and `parameters`, and returns an `AbstractVector` of fluxes.
- Rectangular/singular maps support forward evaluation. Supply one control per
  input, using a constant pulse to hold an input fixed.
- Selected maps cannot overlap physical outputs with each other or direct
  controls. Alternative maps may coexist until selected.

This standalone example evaluates two voltage inputs without building a model:

```julia
using QuantumDevices
q1 = make_flux_tunable_transmon(:q1, 0.25, 12.0)
q2 = make_flux_tunable_transmon(:q2, 0.25, 12.0)
crosstalk(voltages, parameters) = [
    0.02 + 0.4 * voltages[1] + 0.03 * voltages[2],
    0.01 - 0.02 * voltages[1] + 0.5 * voltages[2],
]
map = ControlMap(:cross, crosstalk; inputs=[:left, :right],
    outputs=[q1.variables["flux"], q2.variables["flux"]],
    input_bounds=[(-0.2, 0.4), (-0.2, 0.4)])
map_values(map, (0.1, 0.2)) # Ordered absolute flux tuple
```

The tuple is approximately `(0.066, 0.108)` in normalized flux, in the declared
output order. These are absolute physical setpoints, not voltage corrections.

### Check domains

- `input_bounds` and `output_bounds`: ordered `(lower, upper)` pairs; the scalar
  constructor accepts one pair. They declare domains without clipping values.
- `ControlMap` enforces declared bounds on every `map_values` call and during
  compiled gate evaluation. Sampled maps also enforce their voltage support.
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

The returned sampled `ControlMap` uses piecewise-linear interpolation.
It stores pure knots and captured map-free physical preparation provenance in
`.derivation`; arbitrary experimental and measurement callables are not needed on
reload. A descriptive label does not recreate an arbitrary callback or promise
regeneration. No model build, inversion, or root finding occurs during evolution.

For manually prepared samples, use `ControlMap(...; points, values)` as in the
first cell. Sampled maps error outside voltage support; include pulse
baselines and candidate ranges. Knot crossings introduce slope changes. The
solver retains pulse timing stops but does not root-find voltage-knot crossing
times; check evolution tolerance convergence when these changes affect accuracy.

## Calibration and saving

Use existing pulse paths and links: `CalibrationProblem(prepared,
["bias/amplitude", "bias/delay", "bias/offset"], target; ...)`. Voltage parameters
remain ordinary scalar runtime parameters. Map coefficients stay fixed, and the
normal objective reuses the compiled Hamiltonian and pulse functions. Rebuild-only
envelope candidates also convert voltages before evaluating physical coefficients.
Accepted `result.recipe` retains its endpoint map snapshots.

Save a map on its own or within a device/gate bundle. This continues the first
example and writes a folder named `q_line` under `control_maps`:

```julia
folder = save(map; path="control_maps")
restored_map = load(folder)
```

`name=map.name` selects the folder name; `overwrite=false` protects an existing
folder. Sampled and polynomial responses load without user code. Older affine
and tabulated saved records load as `ControlMap`, including measured derivation
data and captured snapshots. Declared bounds are enforced on these migrated maps
too. Native Julia checkpoints remain version-sensitive.

A custom callable needs a registered `register_io_codec!` implementation to save
and restore its definition. `code_sources` alone does not serialize a closure.
If its codec depends on bundled source, loading requires explicit `allow_code=true`
for trusted code. See [persistence](persistence.md) for codecs and source handling.
A forward map does not imply an inverse; exact affine inverse waveform export is
deferred.

Continue with [calibration](calibration.md) to fit pulse parameters, or
[persistence](persistence.md) to save the captured map and gate.
