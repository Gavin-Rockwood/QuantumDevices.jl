# Gates and evolution

Evolve a prepared gate and extract populations, ordered matrix entries and
leakage. This task assumes [model construction](models.md) and
[gate preparation](gate_recipes.md). For your first driven X rotation, use the
[quickstart](../getting_started/quickstart.md).

Use [gate recipes](gate_recipes.md) to prepare the physical definition,
[pulses](pulses.md) to shape controls, [control maps](control_maps.md)
to convert applied signals, and [calibration](calibration.md) to fit controls.
The example below uses an idle gate with no applied controls to show evolution
and interpretation.

## [Evolve an idle relative phase](@id A-complete-X-rotation)

Free qubit evolution makes phase conventions visible: a superposition moves to
its orthogonal partner even though Pauli-basis populations stay constant. With
`H = Z/2` GHz, a half-ns idle produces `diag(-i, i)` in Pauli basis order.
The `duration` is explicit because this gate has no controls.

```@example gates
using QuantumDevices, QuantumToolbox, CairoMakie
device = QuantumDevice(:phase_evolution)
q = add_component!(device, make_qubit(:q; frequency=1.0))
model_recipe = Recipe(device, [q])
gate_recipe = GateRecipe(model_recipe; duration=0.5)
prepared = build(device, gate_recipe)
result = evolve(prepared; saveat=range(0, 0.5; length=41),
    abstol=1e-9, reltol=1e-9)
U = unitary(result)
target = ComplexF64[-im 0; 0 im]
@assert gate_infidelity(target, U) < 1e-7
gate_infidelity(target, U)
```

The infidelity is close to zero for the whole two-level propagator, including
its relative phase. `unitary` uses the model construction coordinates. The default
`gate_matrix(result)` instead uses energy-ordered reference eigenstates; for this
positive-frequency Pauli qubit that order is reversed from Pauli basis indices.

`evolve` supplies `2π` and merges pulse boundaries with solver stops. In a model
with nonzero idle Hamiltonian its drift remains present; there is no automatic
rotating frame or rotating-wave approximation. Saving on a dense grid requests
output samples; integration boundaries are supplied separately by `pulse_tstops`.

## Plot populations from the saved propagators

Continuing the example above, choose the ordered superposition basis
`[plus, minus]` for projection. Each column
is the evolved input; rows correspond to your chosen output basis.

```@example gates
plus = (basis(2, 0) + basis(2, 1)) / sqrt(2)
minus = (basis(2, 0) - basis(2, 1)) / sqrt(2)
basis_states = [plus, minus]
matrices = [gate_matrix(result;states=basis_states,step=i).data for i in eachindex(result.times)]
ground = [abs2(M[1,1]) for M in matrices]
excited = [abs2(M[2,1]) for M in matrices]
fig = Figure(size=(700,320))
ax = Axis(fig[1,1];xlabel="Time",ylabel="Population",title="Relative phase from idle evolution")
lines!(ax,result.times,ground;label="Initial state",color=:gray,linestyle=:dash)
lines!(ax,result.times,excited;label="Target state",color=:purple)
axislegend(ax; position=:lt)
ylims!(ax,0,1.05)
fig
```

The plot shows transfer between the superposition states `[plus, minus]` during
idle evolution; energy-basis populations remain constant. A coherent gate also has
to act correctly on superpositions, which constrains relative phases. The default
`gate_infidelity(target,M)` includes leakage and those relative phases, while
ignoring a common global phase. See [conventions](../explanations/conventions.md).

Common evolution and retrieval choices:

- `states=nothing`: evolve the full identity; pass ordered kets or labels to save
  only selected input columns while keeping full retained-space dynamics.
- `saveat=nothing`: save the final duration; pass sample times to record a trace.
  The final duration is always included.
- `step=length(result.times)`: retrieve the final saved sample; use a saved index
  for `unitary`, `gate_matrix` or `idle_phases` at an earlier sample.
- `output_states=nothing`: project onto the input basis; supply ordered output
  kets or labels for a different measurement basis.

## Evolve selected inputs

For a larger device, integrate only the columns needed for your target instead
of the full identity. This saves work without replacing the full Hamiltonian by
a smaller projected one.

```@example gates
columns = evolve(prepared;states=basis_states,abstol=1e-9,reltol=1e-9)
M = gate_matrix(columns)
projected_target = ComplexF64[0 -im; -im 0]
@assert gate_infidelity(projected_target, M) < 1e-7
leakage = 1 .- vec(sum(abs2,M.data;dims=1))
(M.data,leakage)
```

Here the matrix is in `[plus, minus]` order, so compare it to the target in
that same basis rather than the Pauli-basis diagonal target above.

A selected-column result has no `unitary(result)`; it contains only its recorded
inputs. `gate_matrix` defaults to those same outputs, or accepts a distinct
`output_states` basis. Projected columns are never renormalized: lost norm is the
probability outside the output subspace. Ordered occupation labels can replace
kets for a model with tracked physical labels.

## Delays, offsets and endpoints

By default, `relative=true` adds the captured target value once to the whole
numeric waveform, including offsets and sequence gaps. For a flux excursion,
use a zero-offset waveform. Explicit `relative=false` replaces a variable's full
value, including its numeric baseline. An additional charge-drive variable can have a
zero reference value assigned in the gate-owned model recipe.

Gate duration defaults to the latest delayed control endpoint. An explicit
duration can include trailing idle time, but cannot cut a pulse short. Without
controls supply a duration. `check_endpoints(prepared;atol=...,rtol=...)` checks
matching with the captured reference explicitly; no smoothing or equality
constraint is imposed silently.

`make_hamiltonian(prepared)` returns the frequency-unit Hamiltonian. For direct
QuantumToolbox solver calls use `make_hamiltonian(prepared;scalar=2pi)` and include
pulse stops yourself. Built-in `evolve` already does both. `idle_phases(result)`
reports unwrapped reference idle phases without applying compensation.

Continue with [gate recipes](gate_recipes.md) for physical flux/microwave terms,
[calibration](calibration.md) for fitting controls, or the full
[transmon–resonator](../tutorials/transmon_resonator_control.md) and
[tunable-coupler](../tutorials/tunable_coupler_control.md) tutorials.

## [Register and share a model recipe](@id Register-and-share-a-model-recipe)

Registration, named recipe sharing and independent copies now have a dedicated
[working gate ownership task](gate_ownership.md). Registration mutates the device
and supplied working gate; detachment returns a copy.

## Merge simultaneous gates

For two already defined compatible working gates `gate_1` and `gate_2`, the
following is illustrative (the gate definitions and `idle_model` are inputs):

```julia
H = make_hamiltonian(idle_model, gate_1 + gate_2)
```

After registration with `add_gate!`, supply the owning device to resolve the
shared model name: `make_hamiltonian(idle_model, gate_1 + gate_2; device=device)`.
The same `device` keyword is available for `check_endpoints(idle_model, gate)`.

`gate_1 + gate_2` merges two compatible gates into a new ordinary `QuantumGate`,
which `make_hamiltonian` compiles using the existing cached idle model. The usual
cached-basis and operator-product compatibility checks apply.

The idle Hamiltonian is included once. Control and added-term names from both
source gates are prefixed with their source gate names, so both may use local
names such as `:drive` and `:charge_drive` when they target different physical symbolic
coefficients. Identical pulses on the same coefficient are included once;
conflicting pulses on that coefficient raise an error naming the source gates.

The merged duration is the longer source duration. Pulses retain their original
delays, offsets, carrier clocks and shapes. The result captures both definitions
independently of later source edits, and supports the ordinary build, evolution,
projection and fidelity APIs. This operation does not concatenate gates in time.

### Keep inherited defaults reusable

Addition compares both sources' effective values, but copies only their explicit
assignments at their original scopes. If both gates inherit a 5-GHz frequency,
the sum still inherits it. A compatible cached model at 4.8 GHz can supply the
baseline. An explicit 5-GHz assignment, even one equal to the default, remains
explicit and rejects reuse at 4.8 GHz. Different effective source values still
reject addition.

This complete example shows the reference behavior with idle gates. Adding
controls follows the same assignment rules.

```@example merged_gate_defaults
using QuantumDevices
device = QuantumDevice(:merge_defaults)
q = add_component!(device, make_qubit(:q; frequency=5.0))
model_recipe = Recipe(device, [q])
frequency = q.variables["ν"]
model = build(device, model_recipe; parameters=Dict(frequency => 4.8))
gate_1 = QuantumGate(:first, GateRecipe(model_recipe; duration=1.0))
gate_2 = QuantumGate(:second, GateRecipe(model_recipe; duration=2.0))
merged = gate_1 + gate_2
@assert make_hamiltonian(model, merged) ≈ make_hamiltonian(model)
@assert model.parameters[frequency] == 4.8
```

Older merged artifacts may have promoted inherited defaults into explicit root
overrides. Loading preserves those assignments. Keep the old files and recreate
the sum from its source gate definitions to recover the intended inheritance.
Preserve genuine explicit assignments when reconstructing the gates.
If the sources are unavailable, the saved value alone cannot establish intent.

For independent bundles, continue to [save and load](persistence.md).
