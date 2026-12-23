# Reuse a captured model safely

Reuse avoids rebuilding a numerical basis when only the controls change. Start
with [model construction](../user_guide/models.md) and
[gate preparation](../user_guide/gate_recipes.md).

## [Compatible reference models](@id Compatible-reference-models)

This complete example compiles a flux excursion in a four-state transmon basis.
Hamiltonians use GHz; compatible times use ns.

```@example model_reuse
using QuantumDevices
device = QuantumDevice(:reuse)
component = add_component!(device,
    make_flux_tunable_transmon(:q, 0.25, 18; d=0.1, dimension=7))
flux = component.variables["flux"]
recipe = Recipe(device, [component]; states=Dict(component => 0:3))
model = build(device, recipe; parameters=Dict(flux => 0.2))
pulse = Pulse(GaussianZero(1; duration=4); amplitude=0.03, offset=0)
gate = GateRecipe(recipe; controls=[Control(:flux, flux, pulse; relative=true)])
hamiltonian = make_hamiltonian(model, gate)
@assert check_endpoints(model, gate)
size(hamiltonian(nothing, 2.0))
```

The result is `(4, 4)`. Compilation preserves the reference basis and labels;
it does not diagonalize, track states, call generators or build implicitly.

Continuing the complete flux-excursion example above, the two independent
branches share `device`, `recipe` and `flux`. Run both before cell 3: compilation
needs the captured numerical model and the compatible gate definition. Only
branch A builds a basis; cell 3 returns a 4×4 Hamiltonian in that basis.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<div class="qd-code-flow__branches qd-code-flow__branches--join">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Capture the operating point</h3>
```

```julia
model = build(
    device, recipe;
    parameters=Dict(
        flux => 0.2),
)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Declare the flux control</h3>
```

```julia
pulse = Pulse(
    GaussianZero(1;
        duration=4);
    amplitude=0.03,
    offset=0,
)
gate = GateRecipe(
    recipe;
    controls=[Control(
        :flux, flux, pulse; relative=true,
    )],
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
<h3>3. Compile using both captures</h3>
```

```julia
hamiltonian =
    make_hamiltonian(
        model, gate,
    )
```

```@raw html
</section>
```

```@raw html
</div>
```

## Compatibility

- Match the captured recipe tree, component/input order, retained states,
  generators, interactions and dressing choices. Equivalent independent scopes
  and snapshots work; execution thread settings do not affect compatibility.
- Effective explicit assignments must match captured values. Downstream
  assignments override upstream ones; omitted assignments inherit the model's.
- Named roots/upstream references require `device=device` to resolve the current
  registry, or `detach(device, gate)` to embed it. The device keyword does not
  rebuild a stale model or waive compatibility checks.
- Added terms require complete products already in `model.operator_products`.
  Missing products require `build(device, gate)` explicitly.
- `QuantumGate` compilation uses its current working recipe. Previously prepared
  gates and historical calibration captures remain independent of later edits.

### Construction dimensions remain part of the capture

An omitted leaf dimension inherits the captured construction dimension during
cached compilation. For example, a resonator constructed with 6 states and then
projected onto 2 states still requires construction dimension 6. An omitted
request or explicit 6 can match, while explicit 2 fails. The final 2×2 matrix
does not establish the original construction dimension.

With `device=device`, the request is captured against current device defaults
before comparison. Changing that default from 6 to 8 rejects reuse. Build a new model to change the basis.
Generators and retained-state selections must still match in every case.

Historical definitions that recorded no construction dimension retain the
omitted/omitted compatibility path. An explicit dimension is rejected when its
equality cannot be proved. Preserve the old model and rebuild from its original
construction inputs when a recorded dimension is needed. Loading cannot infer
it from a projected matrix.

## Control baselines

- `relative=true` (the default) adds the captured value of the control's target once
  to the whole waveform, including sequence gaps, child offsets and times outside
  the pulse. It never reads back the runtime controlled value. Explicit
  `relative=false` replaces the full coefficient with the numeric waveform.
- Pulse and sequence offsets are numeric. `relative=number` supplies an explicit
  additive baseline. `relative=other` selects an atomic parameter from the captured
  model; its exact full String or Symbol name uses the same `.parameters` lookup.
- An unspecified operating-point assignment lets the same relative control use
  another compatible model's baseline. An explicit conflicting assignment fails.
- Mapped `ControlInput` controls accept `relative=false` or a finite real numeric
  baseline in volts. They reject `true` and parameter selectors: physical reference
  values do not define a voltage baseline for a nonlinear control map.
- `check_endpoints(model, gate)` uses the same captured baseline and compatibility
  rules; it returns `true` or throws for a mismatch.

## [Gate terms and projection](@id Gate-terms-and-projection)

Projection must preserve a complete ordered product:

```math
P^\dagger A B P \ne (P^\dagger A P)(P^\dagger B P).
```

- Terms are `Interaction`s. Scoped operators belong to the endpoint's exposed
  inputs; physical operator references also work, including on a `Leaf` endpoint.
- Terms discover all coefficient variables. Conflicting declared defaults are
  rejected before overrides or controls; shared identities must agree.
- A variable already present in the reference uses its captured value. An
  assignment on another operator owner cannot change that reference; controls
  explicitly replace the reconciled value at runtime.
- Additional gate variables resolve from applicable owner-scoped assignments,
  then idle defaults. Fresh builds honor explicit build/downstream overrides;
  cached conversion requires assignments compatible with captured values.
- Extra terms do not enter reference diagonalization. Their physical expressions
  are in `prepared.terms`; projected matrices share the endpoint product cache.
- Local products are projected once before tensor assembly, preserving order and
  adjoints. Reference H, interactions, operators and compilation share that cache;
  upstream numerical models are not retained.

See [projection](projection.md) for the basis argument.

## Phases and capture

- Compilation returns `QobjEvo` with controls or a static `QuantumObject` without
  them, in `E/h` units. Direct solvers need `scalar=2pi`; built-in `evolve`
  converts once.
- `gate_matrix` keeps local/conditional phases and leakage; `idle_phases` reports
  unwrapped `2π E t` without correcting the propagator. No corrected propagators
  or phase histories are stored. Solver failures throw.
- Integration energy centering restores its global phase exactly.
  `remove_vacuum=true` retains a reference-vacuum subtraction, changing only the
  global energy origin. Solver metadata records `remove_vacuum`, `vacuum_energy`
  and `energy_shift`; these options are not passed to the native solver.
- Captures preserve reference values, states, labels, component ordering and
  provenance. They do not freeze external mutable state hidden in callbacks.

Continue to [evolution](../user_guide/gates.md),
[working gate ownership](../user_guide/gate_ownership.md) and
[physical conventions](conventions.md).
