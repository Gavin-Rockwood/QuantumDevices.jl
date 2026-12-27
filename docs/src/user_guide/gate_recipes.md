# Gate recipes

Prepare a time-dependent Hamiltonian by choosing the model parameter a pulse
controls. This task assumes [a numerical model](models.md) and
[pulse shapes](pulses.md); it ends with a Hamiltonian ready for evolution.

## Prepare a frequency excursion

This complete example varies a qubit's frequency around its idle value. The
Hamiltonian is `ν(t) Z/2` in the Pauli construction basis; frequencies use GHz and
time uses ns. It changes relative phase rather than transferring population
between Pauli basis states.

```@example gate_recipes
using QuantumDevices
device = QuantumDevice(:frequency_excursion)
q = add_component!(device, make_qubit(:q; frequency=1.0))
model_recipe = Recipe(device, [q]; name=:idle)
frequency = q.variables["ν"]
pulse = Pulse(GaussianZero(0.3; duration=2.0);
    amplitude=0.1, offset=0)
gate_recipe = GateRecipe(model_recipe;
    controls=[Control(:frequency, frequency, pulse; relative=true)])
prepared = build(device, gate_recipe)
H = make_hamiltonian(prepared)
@assert check_endpoints(prepared)
@assert H(nothing, 0.0) ≈ prepared.model.H
(prepared.recipe.duration, H(nothing, 1.0))
```

The result contains the two-ns duration and midpoint Hamiltonian. With
`relative=true`, the control adds the captured idle frequency once to the
numeric waveform. Its zero endpoints therefore return to the reference
Hamiltonian. See [model reuse](../explanations/model_reuse.md) for using that
control definition with another operating point.

These cells restate the frequency-excursion example without its endpoint checks
or output. Run the shared registration first, then both definition branches
before preparing the gate.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Register the physical qubit</h3>
```

```julia
using QuantumDevices
device = QuantumDevice(
    :frequency_excursion,
)
q = add_component!(
    device,
    make_qubit(
        :q; frequency=1.0,
    ),
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<div class="qd-code-flow__branches qd-code-flow__branches--join">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Select the reference model</h3>
```

```julia
model_recipe = Recipe(
    device, [q]; name=:idle,
)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Declare the frequency control</h3>
```

```julia
frequency = q.variables["ν"]
pulse = Pulse(
    GaussianZero(
        0.3; duration=2.0,
    );
    amplitude=0.1,
    offset=0,
)
control = Control(
    :frequency,
    frequency,
    pulse;
    relative=true,
)
```

```@raw html
</section>
```

```@raw html
</div>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Combine A and B in a gate definition</h3>
```

```julia
gate_recipe = GateRecipe(
    model_recipe;
    controls=[control],
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>3. Capture the prepared gate</h3>
```

```julia
prepared = build(
    device, gate_recipe,
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>4. Compile its controlled Hamiltonian</h3>
```

```julia
H = make_hamiltonian(
    prepared,
)
```

```@raw html
</section>
```

```@raw html
</div>
```


## Choose baselines and duration

Choose the baseline with `Control(name, target, pulse; relative=...)`:

- `true` (default): add the captured target value once to the whole waveform,
  including sequence gaps, child offsets and times outside the pulse window.
- `false`: use the pulse as the target's complete coefficient.
- A finite real number adds that explicit baseline to the whole waveform.
- An atomic parameter or its exact full String/Symbol name: read the baseline
  from the captured model's `.parameters` lookup; short names are not inferred.

Pulse and sequence offsets stay numeric. Mapped `ControlInput` controls accept
`false` or a finite real baseline in volts; they reject `true` and parameter
selectors because physical coefficients do not define input voltages.

Named
controls must have distinct names and targets. Compose pulse contributions inside
one pulse or envelope when they share a target.

Uncontrolled parameters keep
resolved recipe values, with explicit build parameters taking precedence. By default the returned `QobjEvo` ignores runtime `p` and uses captured values;
the `free_parameters` keyword enables selected physical pulse paths at runtime, as
described below.

Without controls, `make_hamiltonian(prepared)` returns a static
`QuantumObject`.

- `duration=nothing`: infer the latest control end, including delays and gaps.
- `duration=T`: permit trailing idle time; reject a control that ends after `T`.
  With no controls, supply this explicitly.
- `check_endpoints(prepared; atol=0, rtol=0)`: explicitly require both endpoints
  to match the reference values. It returns `true` or throws; no smoothing occurs.
- `pulse_tstops(prepared)`: collect pulse boundaries and gate endpoints for solvers.

The value supplied to a physical target must be real and finite. A carrier
can mix a complex envelope into a real waveform. To vary both components
of a complex coupling directly, use [separate real controls](symbolics.md#Represent-a-complex-drive-with-two-real-inputs).

## Choose an explicit or parameter baseline

These alternative controls use the same zero-offset pulse. The second qubit's
frequency is 1.2 GHz, so selecting it as the baseline drives the first qubit
around 1.2 GHz rather than its own 1.0-GHz idle value. Construct one selected
control in a gate; alternatives sharing a target cannot be combined.

```@example control_baselines
using QuantumDevices
baseline_device = QuantumDevice(:baseline_choices)
q = add_component!(baseline_device, make_qubit(:q; frequency=1.0))
reference_q = add_component!(baseline_device, make_qubit(:reference; frequency=1.2))
baseline_recipe = Recipe(baseline_device, [q, reference_q])
frequency = q.variables["ν"]
reference_frequency = reference_q.variables["ν"]
excursion = Pulse(GaussianZero(0.3; duration=2.0); amplitude=0.1)
fixed = Control(:frequency, frequency, excursion; relative=1.2)
by_parameter = Control(:frequency, frequency, excursion; relative=reference_frequency)
by_name = Control(:frequency, frequency, excursion; relative=string(reference_frequency))
by_symbol = Control(:frequency, frequency, excursion; relative=Symbol(string(reference_frequency)))
selected_gate = GateRecipe(baseline_recipe; controls=[by_parameter])
selected_prepared = build(baseline_device, selected_gate)
@assert selected_prepared.model.parameters[reference_frequency] == 1.2
H_parameter = make_hamiltonian(selected_prepared)
H_fixed = make_hamiltonian(selected_prepared.model,
    GateRecipe(baseline_recipe; controls=[fixed]))
@assert H_parameter(nothing, 1.0) ≈ H_fixed(nothing, 1.0)
nothing # hide
```

The baseline is added once after evaluating the whole pulse or sequence, including
its numeric offsets. Parameter selectors resolve against the captured model,
so subsequent component edits do not change an already prepared gate.

## Add a driven Hamiltonian term

Continue the frequency-excursion example to add an independent transverse drive.
The extra variable has a zero static baseline; its control replaces that value.
Extra terms affect evolution but leave `prepared.model`'s reference spectrum and
labels unchanged.

```@example gate_recipes
import Symbolics
amplitude = Symbolics.variable(:transverse_amplitude)
gate_model = draft(model_recipe)
gate_model.overrides[amplitude] = 0.0
drive_term = Interaction(:transverse, amplitude * gate_model.inputs.q.operators.x)
drive_pulse = Pulse(GaussianZero(0.3; duration=2.0); amplitude=0.02)
gate_recipe = GateRecipe(gate_model; terms=[drive_term],
    controls=[Control(:frequency, frequency, pulse; relative=true),
        Control(:drive, amplitude, drive_pulse)])
prepared = build(device, gate_recipe)
@assert check_endpoints(prepared)
size(make_hamiltonian(prepared)(nothing, 1.0))
```

The output remains a two-by-two Hamiltonian in the same construction basis.
Controls must have unique names and targets. Extra terms use `Interaction` and
may introduce variables absent from the reference model. See
[term resolution and complete products](../explanations/model_reuse.md#Gate-terms-and-projection)
for ownership, default conflicts and truncation rules.

The build captures an independent recipe tree, controls, and term definitions.
Use `draft(prepared.recipe)` to obtain an editable copy, or reconstruct a new
`GateRecipe` with changed controls. This is not a calibration snapshot of device
component definitions. Arbitrary callable captured state also remains outside
the snapshot boundary.

Hamiltonian compilation options:

- `scalar=1`: retain `E/h` frequency units. Use `scalar=2pi` for direct
  QuantumToolbox evolution; built-in `evolve` applies its own conversion.
- `herm_check=1e-9`: check and clean final scaled matrices for Hermiticity.
- `free_parameters=()`: capture pulse values; select numeric paths explicitly
  for runtime updates, as shown below.

Static models, free-parameter models, prepared gates and cached-model gate
compilation all accept `scalar::Number`. Scaling and fixed multiplicative factors
are folded into fresh matrices; the cached model operators remain unchanged.
Nonlinear and additive expressions remain runtime coefficients.

See the [gate API reference](../reference/gates.md) for constructor signatures. A larger
[three-transmon control example](https://github.com/Gavin-Rockwood/QuantumDevices.jl/blob/dev/docs/examples/gate_recipes.jl)
combines flux and microwave controls; run it from the repository root with
`julia --project docs/examples/gate_recipes.jl`.

## [Physical gate evolution](@id Physical-gate-evolution)

Continue with [evolve and inspect a gate](gates.md). Built-in `evolve(prepared)`
converts frequency units with `2π`, propagates the full retained space and keeps
physical phases and leakage. The [first rotation](../getting_started/quickstart.md)
provides a complete population-transfer example.

## [Reusing a reference model](@id Reusing-a-reference-model)

To compile another compatible control definition without rebuilding, use
`make_hamiltonian(model, gate_recipe)`. Named definitions also need
`device=device`. Read [model reuse](../explanations/model_reuse.md) for a complete
example and the basis, operating-point and cached-product restrictions. A stale
model is rejected rather than silently rebuilt.

## Numerical pulse geometry and optimization

GateRecipe owns physical pulses, extra terms, metadata and explicit duration policy.
Optimization variables and symbolic pulse links belong to CalibrationProblem; see
[calibration parameterization](calibration.md#Symbolic-pulse-parameterization).
Ordinary `Pulse` and custom `Envelope(f, parameters)` constructors receive numerical
geometry. Use a relative control for an excursion around a captured model value.

An omitted gate duration follows the latest endpoint after a numerical update.
An explicitly supplied duration stays fixed even when it originally equals that
endpoint. Sequence durations derive from segment/child geometry. Physical-time
interpolation nodes must be updated alongside duration; no automatic stretching or
clipping occurs. The calibration updater applies all mapped fields together before
constructor validation, including custom Envelope parameters and carrier fields.

Use `getpath(gate, "drive/duration")` or existing structural paths such as
`controls/1/pulse/duration` to inspect the concrete candidate. `setpath` edits a
physical field and returns a new physical gate; it does not change a calibration
mapping captured on a result. There is no optimization parameter namespace or
`setparameters` API on GateRecipe.

## Inspecting gates and calibration

`display(gate)`, `display(problem)` and `display(result)` show stored summaries:
physical control blocks, optimizer coordinates/bounds, and captured fit/validation
status. `print` uses a bounded one-line summary. A QuantumGate shows its current
working recipe separately from its saved calibration. Printing performs no build,
evolution or validation; `result.solution` retains the backend's own display.

## Reusing a Hamiltonian with scalar pulse parameters

Continuing the transverse-drive example above, select numeric pulse fields when
compiling. Repeated solves use an ordinary
dictionary containing exactly the selected canonical string keys:

```julia
using QuantumToolbox
H = make_hamiltonian(prepared; scalar=2pi,
    free_parameters=("drive/amplitude", "drive/duration"))
params = Dict("drive/amplitude" => 0.2, "drive/duration" => 20.)
initial = state(prepared.model, 0)
times = range(0.0, 20.0; length=41)
solution = sesolve(H, initial, times; params=params, tstops=[0.0, 2.0, 20.0])
```

The same keyword works with `make_hamiltonian(model, gate)` and
`make_hamiltonian(device, gate)`; the device overload builds once. Reference
assignments in `parameters=` remain physical model assignments. All selected
runtime keys are required. Aliases are canonicalized once and duplicates throw.
No hidden derived keys or positional parameter conversion is needed. Nonlinear
Hamiltonian expressions retain products, powers, and adjoints of control values.

Duration-only selection stretches unselected physical widths; selecting a width
as well makes it independent. Sequence placements and total duration follow the
same compiled relationships. Structural choices, derived durations, Slepian
bandwidth, and custom callback state are not scalar runtime selectors.

Direct `sesolve` callers supply valid physical parameter combinations and their
own integration interval and pulse stops. Runtime timing values are constant for
one solve. `evolve(prepared; free_parameters=paths, params=params)` validates the
final fields together and prepares timing once before solving. Its returned
recipe records effective physical values; `result.solver.runtime_parameters`
records the selected canonical values. Each library solve owns its mutable
Hamiltonian workspace.

Next, [evolve and inspect the prepared gate](gates.md), or
[register a working gate](gate_ownership.md).
