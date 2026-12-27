# Pulses and normalized envelopes

Shape and place a physical control waveform before binding it to a gate.
Start with [time/frequency conventions](../explanations/conventions.md); this
complete example plots the effect of stretching a Gaussian in ns.

## See the shape and its placement

```@example pulse_shapes
using QuantumDevices, CairoMakie
e = Gaussian(;duration=20.,sigma=4.)
p = Pulse(e;amplitude=.2,delay=5.)
longer = Pulse(e;duration=40.,amplitude=.2,delay=10.)
t = range(0,55;length=401)
fig = Figure(size=(720,320))
ax = Axis(fig[1,1];xlabel="Time (ns)",ylabel="Control amplitude")
lines!(ax,t,p.(t);label="20 ns window, σ=4 ns")
lines!(ax,t,longer.(t);label="40 ns window, σ=8 ns")
axislegend(ax; position=:lt)
fig
```

The second pulse starts later and has twice the width (`σ=8` ns). Both share a
normalized shape; neither changes the original envelope.

## From a shape to inspection or a driven gate

Run the envelope and pulse cells first; the drive branch continues through
Control to GateRecipe. Times are ns and the driven qubit frequency is GHz;
the pulse's `offset=1.0` supplies the full 1 GHz baseline, so the control uses
explicit `relative=false`. The default relative mode would add the captured
1 GHz again.

```@raw html
<div class="qd-pulse-flow">
<section class="qd-pulse-flow__cell qd-pulse-flow__shape">
<h3>1. Envelope — choose the shape</h3>
```

```julia
using QuantumDevices
envelope = GaussianZero(;
    duration=20.0,
    sigma=4.0,
)
```

```@raw html
</section>
<div class="qd-pulse-flow__arrow" aria-hidden="true">↓</div>
<section class="qd-pulse-flow__cell qd-pulse-flow__pulse">
<h3>2. Pulse — set amplitude and timing</h3>
```

```julia
pulse = Pulse(envelope;
    amplitude=0.1,
    offset=1.0,
    delay=5.0,
)
```

```@raw html
</section>
<div class="qd-pulse-flow__fork" aria-hidden="true"><span>↓</span><span>↓</span></div>
<section class="qd-pulse-flow__cell qd-pulse-flow__inspect">
<h3>A. Inspect the waveform</h3>
<p>Evaluate at the pulse center, 15 ns.</p>
```

```julia
value = pulse(15.0)
```

```@raw html
</section>
<section class="qd-pulse-flow__cell qd-pulse-flow__drive">
<h3>B1. Control — drive a physical parameter</h3>
<p>Bind this pulse to the qubit's frequency.</p>
```

```julia
device = QuantumDevice(
    :pulse_demo)
q = make_qubit(:q;
    frequency=1.0,
)
add_component!(device, q)
control = Control(
    :frequency,
    q.variables["ν"],
    pulse;
    relative=false,
)
```

```@raw html
</section>
<div class="qd-pulse-flow__drive-arrow" aria-hidden="true">↓</div>
<section class="qd-pulse-flow__cell qd-pulse-flow__gate">
<h3>B2. GateRecipe — combine model and control</h3>
<p>Continue B1. This declares a gate; it does not build or evolve it.</p>
```

```julia
model_recipe = Recipe(
    device,
    [q],
)
gate_recipe = GateRecipe(
    model_recipe;
    controls=[control],
)
```

```@raw html
</section>
</div>
```

Common physical keywords:

- `duration`: reference time window; widths, supported centers, nodes and ramps
  use the same time unit. Internally shape coordinates are normalized to `[0,1]`.
- `amplitude=1`: scale the envelope; negative and complex values are supported
  for unmodulated pulses.
- `offset=0`: numeric baseline, also returned outside the closed pulse window.
  An explicit absolute control uses this full waveform; the default relative control adds its
  captured target value once after pulse/sequence evaluation.
- `delay=0`: place the whole waveform relative to its parent's onset.

A standalone variation adds an offset and stretches the same envelope:

```julia
using QuantumDevices
e = Gaussian(; duration=20., sigma=4.)
pulse = Pulse(e; amplitude=.2, offset=.05, delay=3.)
stretched = Pulse(e; duration=40.) # effective sigma is now 8
```

- Duration-only changes stretch widths, nodes and DRAG beta. `Pulse.duration`
  forwards the envelope duration; it is not a second stored timing field.
- Explicit overrides produce a new wrapper sharing its shape payload. To keep
  physical sigma/beta fixed while changing duration, supply both fields together.
- Gaussian is centered at half-window; it has no `center` keyword. Sech/Bump
  support physical centers; Bump takes a support half-width and dimensionless `k`.
- GaussianZero, GaussianSquare, ErfSquare, SineSquared, Cosine, Blackman,
  Slepian, DRAG and RampedFlattop also require a duration.

Compare shapes at the same duration (continuing the plotted example):

```@example pulse_shapes
shapes = (
    ("Gaussian", Gaussian(;duration=20.,sigma=4.)),
    ("GaussianZero", GaussianZero(;duration=20.,sigma=4.)),
    ("SineSquared", SineSquared(;duration=20.)),
    ("Blackman", Blackman(;duration=20.)),
    ("RampedFlattop", RampedFlattop(4.;duration=20.)),
)
shape_times = range(0,20;length=401)
gallery = Figure(size=(900,280))
for (column, indices) in enumerate((1:2,3:4,5:5))
    ax = Axis(gallery[1,column];xlabel="Time (ns)",ylabel="Envelope")
    for index in indices
        label, envelope = shapes[index]
        lines!(ax,shape_times,envelope.(shape_times);label)
    end
    axislegend(ax; position=:lt)
end
gallery
```

Gaussian has nonzero endpoints; GaussianZero subtracts that baseline.
SineSquared/Blackman taper, while RampedFlattop has a constant middle section.
Choose a window for the physical endpoint behavior you need.

## Symbolic envelopes

Envelope calls accept symbolic local time and real symbolic parameters by default.
Local time starts at the beginning of the shape. `envelope(t)` uses its reference
duration and `envelope(t, duration)` changes the evaluation duration.

For DRAG, the Q component equals beta times the physical time derivative of the
I component at an interior point.

```@example symbolic_envelope
using QuantumDevices
import Symbolics
Symbolics.@variables t T σ β

envelope = DRAG(σ; duration=T, beta=β)
field = envelope(t)
derivative = Symbolics.expand_derivatives(Symbolics.Differential(t)(real(field)))
point = Dict(t => 0.3, T => 1.0, σ => 0.2, β => 0.03)
quadrature = evaluate(imag(field), point, Dict())
derivative_quadrature = evaluate(β * derivative, point, Dict())
@assert quadrature ≈ derivative_quadrature
(; quadrature, derivative_quadrature)
```

Interpolation requires a concrete normalized sample grid. Slepian computes its
weights from numerical bandwidth and sample count. A numerical `Pulse` still
requires concrete envelope, timing and modulation data.

## Regions and short compositions

Combine selected rise/fall regions with a plateau. This complete example produces
a 32-ns waveform: 5-ns rise, 20-ns plateau, 5-ns fall, then 2 ns at zero.

```@example pulse_sequence
using QuantumDevices, CairoMakie
window = SineSquared(; duration=10.)
e = EnvelopeSequence(
    (shape=window.rising,),
    (shape=Constant(; duration=20.),),
    (shape=window.falling,),
    (shape=Constant(; duration=2.), scale=0),
)
pulse = Pulse(e; amplitude=.2)
times = range(0,e.duration;length=401)
fig = Figure(size=(720,300))
ax = Axis(fig[1,1];xlabel="Time (ns)",ylabel="Control amplitude")
lines!(ax,times,pulse.(times))
vlines!(ax,[5.,25.,30.];color=:gray,linestyle=:dash)
fig
```

- `.rise`/`.fall`: normalized interval metadata or `nothing`.
  `.rising`/`.falling`: actual views sharing the original shape payload.
- View duration defaults to its fraction of the reference duration. Constructor
  intervals use physical time and normalize once; missing regions throw.
- Gaussian, SineSquared, Blackman and Slepian expose geometric half-windows,
  without guaranteeing monotonicity.
- Pieces use `shape`, `duration=nothing`, `scale=1`; `Segment` is equivalent.
  Scale can be finite real/complex; piece duration stretches an envelope/region.
- Sequence duration is the sum of pieces. Whole-sequence stretching fails,
  including for nested sequence pieces. Joins belong to the next piece; the last
  piece owns the final endpoint. Pieces have no delays, carriers or offsets.
- `RampedFlattop(5.; duration=30.)` evaluates rise/plateau/fall directly.
  Builtin ramps are `:linear`, `:smoothstep`, `:sine_squared`. Custom regions
  sample forward; choose `.rising`/`.falling` explicitly instead of assuming reversal.

## Independent pulses and clocks

Use `PulseSequence(pulses...; offset=0, delay=0)` for independent full pulses.
Use `EnvelopeSequence` above for pieces of one envelope.

- First child delay is from sequence onset; later delays are gaps after the
  preceding child. Duration includes gaps but excludes the sequence's own delay.
- Active children supply their complete offsets; gaps use the sequence offset.
  Nested clocks are local to the immediate parent.
- `Pulse(e, frequency; phase=0, reference=:pulse, ...)` mixes complex `I+iQ`:
  `offset + amplitude*(I*cos(θ)-Q*sin(θ))`. Here amplitude/offset must be real.
- Frequency is cycles/time; phase is radians. `reference=:sequence` uses the
  immediate parent clock including child delay; standalone it uses input time.
- `pulse_tstops` gives placed boundaries, joins and knots for solver stops.

### Sample exact joins and the final endpoint

This complete example uses two flat pulses with fractional durations in ns.
The second child owns the join. The final child also owns the sequence's declared
end, even when floating-point addition gives `0.30000000000000004` ns.

```@example fractional_pulse_boundaries
using QuantumDevices
pulse = PulseSequence(
    Pulse(Constant(; duration=0.1); amplitude=1),
    Pulse(Constant(; duration=0.2); amplitude=2))
stop = pulse.delay + pulse.duration
@assert pulse(0.1) == 2
@assert pulse(stop) == 2
@assert pulse(nextfloat(stop)) == 0
@assert last(pulse_tstops(pulse)) == stop
```

There is no tolerance window extending the pulse. A positive gap returns the
sequence offset, including the preceding child's end. The next child becomes
active at its onset. Recipe, compiled and runtime-overridden evaluations use
the same ownership rule, also for nested sequences. `EnvelopeSequence` likewise
passes the last piece its declared local endpoint.

Recompiling a saved fractional sequence can therefore change an exact-end sample
that previously returned the sequence offset. Preserve the original file and
compare `pulse_tstops` and boundary samples after loading. A nonzero final drive
is now visible to `check_endpoints`. Choose an envelope with the required physical
endpoint.

## Custom functions, parameters and saved pulses

This continuation of the pulse examples defines and edits a normalized callback:

```julia
custom = Envelope((p,u)->p.level*u^2, (;level=.4); duration=10., rise=(0.,10.))
changed = setpath(custom, "parameters/level", .8)
```

- Callbacks receive `(parameters, normalized_time)` without arity guessing.
  Constructors may call endpoints; evaluation requires finite scalar output.
- Migrate `oldf(p,t,d)` explicitly as `(p,u)->oldf(p,u*T,T)` with `duration=T`.
- DRAG uses normalized `g′(u)` and coefficient `beta/T`: stretching preserves
  the complete I/Q field. Region selection adds no derivative factor.
- Physical slash paths include `envelope/sigma`, `envelope/times/2` and
  `envelope/segments/1/scale`; normalized fields and caches are excluded.
- `duration` and `envelope/duration` alias one target; duplicate fitting writes
  fail. Derived sequence totals are not selectable. Fitting coordinates are
  finite real scalars; direct edits can set complex scales.

## Persistent recipes and compiled waveforms

`PulseRecipe(envelope; kwargs...)` owns a definition; `Pulse(recipe)` compiles it.
Convenience `Pulse(envelope; ...)` remains available. `PulseSequence` returns a
`Pulse` with `recipe isa PulseSequenceRecipe`; dispatch on recipes, not the constructor.

This continuation shows evaluation-time physical overrides:

```julia
pulse = Pulse(Gaussian(2.; duration=10.); amplitude=0.3)
pulse(5.; amplitude=0.4)
pulse.f(5.; parameters(pulse)...)
pulse(5.; duration=20., envelope=(sigma=2.,))
```

- `parameters(pulse)` returns its exact cached physical `NamedTuple`, with flat
  canonical keys such as `Symbol("envelope/segments/1/shape/sigma")`.
- `calibration_parameters` returns `path => (path, value)`. Segment starts and
  total sequence durations follow children; gate paths may omit `shape/` when
  unambiguous.
- An explicitly supplied width stays physical, even if equal to its original
  default. Flat parameter splats explicitly supply every included field.
- Unknown/structural keywords throw. `recipe`, `f` and cached `parameters` are
  not editable with `setpath`; physical edits return a freshly compiled pulse.
- Slepian bandwidth and explicit custom-state edits require `setpath` and
  recompilation; unchanged defaults still work in `parameters(pulse)...`.
- Builtin samples and explicit custom state are independently captured in
  immutable storage. Opaque mutable closure captures are outside reproducibility.

## Save and migrate a pulse

- Current standalone records store version-3 recipes and compile fresh callables
  on load; version-1 physical and version-2 normalized records remain readable.
- Old v1 adapters preserve physical widths, off-center Gaussians, callback
  conventions, interpolation and ramp reversal as duration changes. They infer no
  regions and adopt no normalized stretching rules.
- Migrating old source calls is separate from loading old files; existing research
  notebooks are not rewritten automatically.
- Native JLD2 callable loading needs trusted files and compatible definitions.
  Portable bundles require callable codecs and explicit code-loading consent.

See [saving and loading](persistence.md), the [pulse API](../reference/gates.md),
and runnable `docs/examples/pulses.jl`. Next, [bind controls](gate_recipes.md) or
[select calibration paths](calibration.md).
