# How the workflow fits together

After the [first rotation](quickstart.md), use this page to see where a physical
definition becomes a numerical calculation and where its result is interpreted.
Each transition has a separate purpose; a recipe itself cannot be evolved.

## Build a model and choose a calculation

`Recipe` selects device inputs, interactions and retained states. Building it
produces the Hamiltonian and states used by spectral and gate calculations.

Run this shared frequency-excursion setup first. It supplies the variables for
all flows on this page; declaring it performs no numerical build.

```julia
using QuantumDevices
device = QuantumDevice(:frequency_excursion)
q = add_component!(device, make_qubit(:q; frequency=1.0))
model_recipe = Recipe(device, [q]; name=:idle)
frequency = q.variables["ν"]
pulse = Pulse(GaussianZero(0.3; duration=2.0);
    amplitude=0.1, offset=0)
control = Control(:frequency, frequency, pulse; relative=true)
gate_recipe = GateRecipe(model_recipe; controls=[control])
```

Build the model first, then run either independent branch.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Build the reference model</h3>
```

```julia
model = build(
    device, model_recipe,
)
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
<h3>A. Inspect the spectrum</h3>
```

```julia
energies = model.spectrum
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Compile compatible controls</h3>
```

```julia
H = make_hamiltonian(
    model, gate_recipe,
)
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


Follow [the coupled-model tutorial](../tutorials/coupled_models.md) for spectra.
Reuse keeps the captured basis and operating point; see
[model reuse](../explanations/model_reuse.md) for compatibility and required
operator products. A fresh gate build constructs its own reference model.

## Connect a pulse to the Hamiltonian

A pulse becomes a physical control when `Control` pairs it with a scalar target.
`terms` optionally adds driven operator expressions to the reference Hamiltonian.

With the shared setup above, these declaration cells show how the frequency
pulse enters the gate. Run them in order. The captured reference frequency is
1 GHz; `relative=true` adds it to the zero-offset waveform.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Set the frequency waveform</h3>
```

```julia
pulse = Pulse(
    GaussianZero(
        0.3; duration=2.0,
    );
    amplitude=0.1,
    offset=0,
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
<h3>2. Bind the physical target</h3>
```

```julia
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
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>3. Declare the gate</h3>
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
</div>
```


- Absolute controls replace the full target value; relative controls add the
  captured target value once to the numeric waveform.
- `duration=nothing` follows the last control endpoint; `duration=T` fixes it.
- Extra terms drive evolution without changing the reference spectrum or labels.

See [pulses](../user_guide/pulses.md) and
[gate preparation](../user_guide/gate_recipes.md) for complete examples.

## Prepare, evolve and interpret

`build(device, gate_recipe)` and `build(device, quantum_gate)` both return a
`PreparedGate`; the latter uses the working `QuantumGate.recipe`.

Continue the shared frequency gate. Build and evolve first, then inspect either
output independently. This frequency excursion changes relative phases.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Prepare the gate</h3>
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
<h3>2. Propagate the full model space</h3>
```

```julia
result = evolve(prepared)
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
<h3>A. Measure in energy-state order</h3>
```

```julia
M = gate_matrix(
    result;
    states=[(0,), (1,)],
)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Retrieve the full-input propagator</h3>
```

```julia
U = unitary(result)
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


Built-in `evolve` applies `2π` once and retains the full model space. Projecting a
matrix changes the measurement basis, not the propagation space; entries retain
physical relative phases and leakage. Direct solvers need `scalar=2pi` when
compiling a Hamiltonian in frequency units. Follow
[evolution and result inspection](../user_guide/gates.md).

## Fit a control and check the candidate

For a complete transverse-amplitude fit, follow the
[calibration procedure](../user_guide/calibration.md). It defines the prepared
gate, adjustable pulse paths and ordered target before solving, validating and
explicitly adopting the candidate.

Inspect `result.solution.retcode` and the explicit validation loss before
adopting a candidate. Solving does not establish useful gate behavior by itself.
Continue with [calibration](../user_guide/calibration.md).

## [Register to share; detach to copy](@id Register-to-share;-detach-to-copy)

Registration changes a working gate to refer to a shared device recipe. `detach`
returns an independent copy of the current definition; it does not remove the
registered gate. Earlier prepared gates and calibration captures remain separate.
See [gate registration](../user_guide/gate_ownership.md)
for the complete procedure.

## [Reuse a model for simultaneous controls](@id Reuse-a-model-for-simultaneous-controls)

Compatible simultaneous gates can compile against an existing model. Their idle
Hamiltonian appears once, and the captured basis and required complete operator
products must already be compatible. Follow
[model reuse](../explanations/model_reuse.md) for the
supported calls and restrictions.

## [Save the device or an independent gate](@id Save-the-device-or-an-independent-gate)

Saving a device includes its physical context and registries. Saving an independent
gate preserves its embedded definition, but building it still needs a compatible
device. Loading restores objects without building, calibrating or evolving them.
Follow [saving and loading](../user_guide/persistence.md) for bundle layout and
runnable save/load procedures.
