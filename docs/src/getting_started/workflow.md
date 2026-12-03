# How the workflow fits together

After the [first rotation](quickstart.md), use this page to see where a physical
definition becomes a numerical calculation and where its result is interpreted.
Each transition has a separate purpose; a recipe itself cannot be evolved.

## Build a model and choose a calculation

`Recipe` selects device inputs, interactions and retained states. Building it
produces the Hamiltonian and states used by spectral and gate calculations.

```mermaid
flowchart TD
    accTitle: Build once and inspect a model
    accDescr: Build a Recipe in a device context to get a NumericalModel, then inspect its spectrum or use it to compile compatible controls.
    inputs["device + model_recipe"] --> build["build(device, model_recipe)"]
    build --> model["NumericalModel"]
    model --> uses["Inspect: model.spectrum<br/>States: state(model, label)<br/>Reuse: make_hamiltonian<br/>(model, gate_recipe)"]
```

Follow [the coupled-model tutorial](../tutorials/coupled_models.md) for spectra.
Reuse keeps the captured basis and operating point; see
[model reuse](../explanations/model_reuse.md) for compatibility and required
operator products. A fresh gate build constructs its own reference model.

## Connect a pulse to the Hamiltonian

A pulse becomes a physical control when `Control` pairs it with a scalar target.
`terms` optionally adds driven operator expressions to the reference Hamiltonian.

```mermaid
flowchart TD
    accTitle: Assemble a physical gate definition
    accDescr: A pulse and physical scalar target form a Control. GateRecipe combines controls, a model recipe and optional Interaction terms.
    inputs["Pulse + scalar target"] --> control["Control<br/>(name, target, pulse)"]
    control --> gate["GateRecipe(model_recipe;<br/>controls, terms)"]
    gate --> meaning["model_recipe: reference H<br/>controls: replace scalar values<br/>terms: extra driven operators"]
```

- A control replaces its target's full value; `offset` sets its baseline.
- `duration=nothing` follows the last control endpoint; `duration=T` fixes it.
- Extra terms drive evolution without changing the reference spectrum or labels.

See [pulses](../user_guide/pulses.md) and
[gate preparation](../user_guide/gate_recipes.md) for complete examples.

## Prepare, evolve and interpret

`build(device, gate_recipe)` and `build(device, quantum_gate)` both return a
`PreparedGate`; the latter uses the working `QuantumGate.recipe`.

```mermaid
flowchart TD
    accTitle: Choose an output from a prepared gate
    accDescr: Build a physical gate in its device context, evolve the PreparedGate, then retrieve projected gate matrices or the full-space unitary. Hamiltonian compilation for direct solvers is explained in the accompanying text.
    build["build(device, gate_recipe)"] --> prepared["PreparedGate"]
    prepared --> result["evolve(prepared)<br/>GateEvolution"]
    result --> inspect["gate_matrix(result; states)<br/>ordered amplitudes and leakage<br/>unitary(result)<br/>full-input evolution only"]
```

Built-in `evolve` applies `2π` once and retains the full model space. Projecting a
matrix changes the measurement basis, not the propagation space; entries retain
physical relative phases and leakage. Direct solvers need `scalar=2pi` when
compiling a Hamiltonian in frequency units. Follow
[evolution and result inspection](../user_guide/gates.md).

## Fit a control and check the candidate

```mermaid
flowchart TD
    accTitle: Turn a physical gate into a checked working gate
    accDescr: Prepared gate, adjustable paths and an ordered target define a CalibrationProblem. Solving captures a CalibrationResult, validation returns a new checked result, and explicit adoption makes a QuantumGate.
    inputs["PreparedGate + pulse paths<br/>ordered target matrix"] --> problem["CalibrationProblem"]
    problem -->|solve| result["CalibrationResult<br/>candidate recipe and native solution"]
    result -->|validate_calibration| checked["New CalibrationResult<br/>validation loss"]
    checked --> adopt["QuantumGate(name, checked)<br/>working recipe and saved result"]
```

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
