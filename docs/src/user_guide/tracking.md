# Tracking states and dressed labels

Energy ordering alone changes at crossings. `track_states` associates states
between successive parameter values by squared overlaps, retaining initial labels.
Auxiliary histories such as energies are reordered using the same matches.
Normally all samples use the same coordinates, so omit `transports` and
`seed_transport`. Changing eigenvectors or energy ordering does not itself change
coordinates. See [When transports are needed](state_labeling.md#When-transports-are-needed)
for rebuilt models whose retained basis changes.

```@example tracking
using QuantumDevices, QuantumToolbox, CairoMakie
values = range(-1, 1; length=41)
spectra = [eigenstates(0.5δ * sigmaz() + 0.1 * sigmax()) for δ in values]
energies = [s.values for s in spectra]
states = [begin
    λ, ψ = s
    ψ
end for s in spectra]
tracked = track_states(states; other=(energies=energies,))
@assert tracked.total_steps == length(values)
fig = Figure(size=(700, 320))
ax = Axis(fig[1, 1], xlabel="Detuning", ylabel="Tracked energy")
for label in 1:2
    lines!(ax, values, tracked.other.energies[label, :]; label="state $label")
end
axislegend(ax; position=:lt)
fig
```

The curves follow overlap-matched branches through the avoided crossing, rather
than assigning a new label by energy at every point. The example uses fixed Pauli
coordinates, so no transport maps are needed.

## Select outputs and matching

- `keys`: explicit unique labels; default `(0,), (1,), …`.
- `other`: candidate-indexed histories reordered with the states. Finite real
  `energies` enable energy-degeneracy diagnostics.
- `save_steps`: `:all`, `:end`, or increasing one-based sample indices. All samples
  are processed even when only a subset is saved.
- `method=:quick`: best available candidate in reference order; candidate order
  breaks ties. `:global` maximizes total squared overlap across assignments.

Multiple saved samples have key rows and sample columns; one saved sample yields
vectors. Selected kets are phase-aligned without changing inputs; auxiliary values
are only reordered. See [tracking semantics](../explanations/state_tracking.md#Generic-tracking-and-saved-samples).

## Read continuity diagnostics

- `minimum_overlaps`: weakest squared overlap encountered along each path.
- `cumulative_log_overlaps`: log of the product of matched squared overlaps.
- `low_overlap`, `degenerate`, `ambiguous`: warnings to inspect the matching.

These are sampling-dependent continuity diagnostics, not probabilities that a
label is correct or fidelities to a fixed state. Refine the path near small gaps;
individual labels inside degenerate subspaces remain nonunique.

### Fresh and baked model diagnostics

A regular fresh build without explicit `at` references tracks product-state
labels along each new interaction ramp at the requested bias. When parameters
change in a baked model and a stage keeps its captured frame, that stage instead
matches its already dressed reference states to target eigenstates in one
transition. Adaptive downstream stages may dress again or inherit diagnostics.
These paths need not produce the same ambiguity counts, even for similar spectra.

A changed fixed-frame solve preserves the diagnostic history that established
its reference labels. It merges path minima, adds log overlaps and carries
low-overlap and degeneracy warnings forward per occupation. Earlier warnings
keep the threshold used at their stage. An unchanged build at baked defaults
reuses the stored history.

For each occupation `key`, `model.labeling.diagnostics(key)` provides
`minimum_overlap`, `low_overlap`, `degenerate`, and `ambiguous`. The minimum is
of matched squared overlaps, with a default low-overlap threshold of 0.5.
`ambiguous` is the union of the low-overlap and degeneracy flags. Compare shared
keys across builds, and require compatible
coordinates before comparing kets from different projection bases. Spectral
agreement alone does not validate labels.

Models returned by `build(baked)` also provide
`model.labeling.accuracy.phases(key)`. Its `baking` and `evaluation` entries each
hold a `LabelDiagnostic` or `nothing` when that phase contributed no diagnostic.
The cumulative diagnostic remains in `model.labeling.diagnostics(key)`.
An unchanged evaluation has `evaluation=nothing`. Adaptive rebuilds merge the
selected input histories with their new ramp and discard the replaced parent's
ramp. Each call starts from the captured defaults.

The model display gives a cumulative ambiguity count and separate phase counts.
An occupation can appear in both phase counts. Do not add them to compute the
cumulative count. Ordinary direct builds and older stored results can omit the
phase array, so use `hasproperty(model.labeling.accuracy, :phases)` when handling
both. Rebuild source recipes to recover history missing from older results.

See the [executable fresh/baked comparison](recipes_with_macros.md#Compare-label-diagnostics-across-builds)
and [tracking semantics](../explanations/state_tracking.md) for context.

## [Dressed states](@id Dressed-states)

Recipes label product states by tracking each node's new interaction ramp.
`model.states(0, 1)` returns a dressed ket; `model.energies(0, 1)` returns its
energy. Follow [state labeling](state_labeling.md) for ramp options and lookups.

## Choose execution workers

Illustrative continuation for your existing device and model recipe:

```julia
model = build(device, recipe; dressed_threads=4, tracking_threads=2)
```

- Launch Julia with `--threads=4` or more.
- `dressed_threads=nothing` honors each node's `dressing_options.thread_count`;
  a positive `Int` overrides it for this build without changing captured recipes.
- `tracking_threads=missing` inherits the effective dressed count. Supply a
  positive `Int` to limit overlap workers independently.
- Generic `track_states(history; tracking_threads=2)` uses the same worker option.

The build settings also apply to gate builds and device-backed gate evolution.
Workers are capped by available default-pool threads and sample count. They do not
change Julia or BLAS thread settings; parallel dense overlaps can cost more for
small histories. See [execution details](../explanations/state_tracking.md#Tracking-workers).

Continue with [changing-coordinate transports](../explanations/state_tracking.md#When-transports-are-needed)
only when successive samples use different physical basis vectors.
