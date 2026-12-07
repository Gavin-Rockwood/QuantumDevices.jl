# Floquet modes, resonances and Stark shifts

After [gate evolution](gates.md), use Floquet analysis to study a genuinely
periodic Hamiltonian and estimate a driven resonance. Use `E/h` units: GHz with
ns. Propagation applies `2π` once; a finite pulse is not automatically periodic.

## Reference modes and physical states

This complete small example returns quasienergies, periodic modes and physical
states at 0.3 ns. Its drive has period 1 ns.

```@example floquet_basis
using QuantumDevices, QuantumToolbox
H = QobjEvo((0.17sigmaz(), (0.08sigmaz(), (p,t) -> cos(2pi*t))))
fb = get_floquet_basis(H, 1.0;
    evolution_settings=(;abstol=1e-10,reltol=1e-10))
fb.e_quasi       # half-open principal zone [-1/(2T),1/(2T))
fb.states        # modes at fb.t0
modes = propagate_floquet_modes(fb, H, 0.3)
physical = propagate_floquet_states(fb, H, 0.3)
(; quasienergies=fb.e_quasi, mode_count=length(modes))
```

The same calculation separates into the cells below. Run cells 1–2, then either
independent branch at 0.3 ns. Reference construction and both propagation calls
perform numerical evolution. Supply the same Hamiltonian again: the basis does
not store it. Branch A omits the dynamical phase; branch B includes it.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Define the periodic Hamiltonian</h3>
```

```julia
using QuantumDevices
using QuantumToolbox
H = QobjEvo((
    0.17sigmaz(),
    (0.08sigmaz(),
        (p, t) -> cos(2pi*t)),
))
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Capture the reference modes</h3>
```

```julia
fb = get_floquet_basis(
    H, 1.0;
    evolution_settings=(;
        abstol=1e-10,
        reltol=1e-10,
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
<div class="qd-code-flow__branches">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Periodic micromotion</h3>
```

```julia
modes =
    propagate_floquet_modes(
        fb, H, 0.3,
    )
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Physical states</h3>
```

```julia
physical =
    propagate_floquet_states(
        fb, H, 0.3,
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

- `fb.e_quasi`: frequency-unit quasienergies folded into `[-1/(2T), 1/(2T))`.
- `fb.states`: reference modes at `fb.t0`.
- `propagate_floquet_modes`: periodic micromotion without dynamical phase.
- `propagate_floquet_states`: includes `exp(-2πim*e*(t-t0))`.
- `t0`: reference time; the cosine phase still uses absolute time.
- `params`: supply the same parameters to both reference evaluation and propagation.

A stored basis contains neither H nor executable closures; provide the same drive
again after loading. Folded static energies can have nonconstant periodic modes.

Schur modes retain measured unitarity, eigenvalue-radius, Gram and eigen-residual
defects in `fb.diagnostics`. Excess defects error; the matrix is never silently
projected to a unitary matrix. Near-degenerate modes are gauge-dependent within
their subspace. Individual labels there are not uniquely physical.

## Sweeps and resonance fitting

Optional manual continuation of the preceding imports: this resonance scan
performs multiple Floquet solves and is not executed by the documentation build:

```julia
frequencies = range(0.8, 1.2; length=17)
references = [basis(2,0), basis(2,1)]
result = find_resonance(0.5sigmaz(), sigmax(), 0.06,
    frequencies, references; keys=[:zero,:one], reference_frequency=1.0,
    evolution_settings=(;abstol=1e-10,reltol=1e-10))
shift = stark_shift(result)
figure, axes = plot_resonance(result)
```

The default drive is `amplitude*cos(2π*f*t+phase)*drive`, with phase zero.
Use `phase=-pi/2` for the old sine convention. Amplitude multiplies the supplied
operator; it is not automatically a Rabi frequency or physical voltage.
Resonance frequencies are sorted and require a bracketed avoided crossing.
Circular gaps account for quasienergy-zone seams. The reported `drive_time` is
only the approximate isolated-two-state value `1/(2*minimum_gap)`.

Illustrative adaptation for an existing labeled `model`, its `transmon` component,
and your chosen `amplitude` and `frequencies`: use physical component operators.

```julia
result = find_resonance(model, transmon.operators["charge"], amplitude, frequencies;
    states=[(2,0),(0,1)])
shift = stark_shift(result) # captured |Eb-Ea|/photon_order reference
```

The model adapter uses cached complete projected operator products. It does not
multiply individually projected factors, rebuild the model, or infer scope
compatibility from names. An operator bound to an original draft recipe can have
a different scope after capture; prefer component operators or the captured
recipe binding. Missing whole products require an explicit model rebuild.

Stark shift means fitted drive frequency minus a specified bare drive frequency,
not subtraction of raw folded quasienergies. Override `reference_frequency`
explicitly, or use `stark_shift(result, model; states=..., photon_order=...)`.
A low-level result without a captured baseline errors when the reference is
omitted. Photon order changes the baseline divisor; the supplied drive still
has fundamental period `1/f` and no physical branch is inferred automatically.

`result.sweep.tracking` is the current TrackingResult: key rows and sample
columns, with quasienergies in `.other.quasienergies`. Nearest/second-nearest
circular gaps and Floquet degeneracy flags consider all candidate modes, including
unselected modes and seam neighbors. They are distinct from generic linear
energy-degeneracy flags. Fit residuals, tracking overlaps and competing-mode
flags do not certify two-state isolation or gate fidelity.

### Configure a generic sweep

- `floquet_sweep(factory, points, periods; seed, keys, save_steps=:all)` keeps point
  order and calls the factory once per point, including repeats.
- `save_steps=:end` or increasing indices select retained output, not execution.
- `floquet_threads=1`: default sample workers. Parallel workers require independent
  QobjEvo/callback workspaces.
- `tracking_kwargs`: tracking worker settings and matching options.

Selected histories are retained; raw candidate histories are still materialized
transiently. No global BLAS settings change. See
[state tracking](../explanations/state_tracking.md) for matching semantics.

## Saving data and migrating old code

Attach a FloquetBasis, FloquetSweep, AvoidedCrossingFit or ResonanceResult with
`attach_artifact!(gate, :resonance, result)`. Device folders restore them without
running a factory, solver, tracker or fitter. No native LsqFit object is required.
Saved sweeps and fits can be plotted directly; new micromotion still needs H.

Replace legacy `basis.modes(t)` with explicit mode propagation, `basis.T` with
`basis.period`, string-keyed sweep dictionaries with `.tracking`, old dictionaries
of seed states with ordered vectors/keys, and N×2 resonance arrays with key rows.
Use `evolution_settings=(;abstol=...,reltol=...)` instead of direct solver kwargs
or `propagator_kwargs`. The old native `fit.fit` is replaced by portable normalized
parameters, normalization scales and numerical diagnostics. There is no implicit
repeated-point cache or legacy tracking-method callback.

Use [gate evolution](gates.md) to validate an actual pulse: a fitted Floquet
resonance and estimated transfer time do not establish gate fidelity.
