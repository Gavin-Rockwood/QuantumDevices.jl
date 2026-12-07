# Tracked data and dressed states

After [building a coupled model](../tutorials/coupled_models.md), identify which
state belongs to a physical occupation and inspect how reliably that label was
followed. Occupation keys are zero-based energy-level tuples; array indices are
one-based.

## Look up a physical state

Illustrative continuation for a built `model` with component order
`(:q1, :coupler, :q2)`:

```julia
model.energies(1, 0, 0)       # energy of the state carrying this occupation label
model.states(1, 0, 0)         # physical eigenvector, in construction coordinates
stateindex(model, 1, 0, 0)   # zero-based energy rank, not a coordinate index
model.energies[1:5]          # ordinary one-based energy-ordered slice
model.eigensystem.components
```

- Use complete keys in `model.eigensystem.components` order. Grouped inputs come
  first, then automatic inputs, recursively flattened.
- Retained states keep their original keys; they are not renumbered.
- For `dressing=false`, ordinary indexing works; occupation lookup errors.
- Use the returned eigenvector in `H * state = energy * state`. A coordinate
  `basis` ket is interchangeable only when that construction Hamiltonian is diagonal.

## [Array containers with shared tracking](@id Array-containers-with-shared-tracking)

Continuing the same built model:

```julia
model.states.tracking === model.energies.tracking
model.eigensystem.tracking.accuracy.minimum_overlaps(1, 0, 0)
model.eigensystem.tracking.diagnostics(1, 0, 0)
```

`TrackedData` supports ordinary array indexing and keyed lookups. `copy`, slices,
broadcasts and arithmetic produce editable arrays; stored arrays and QuantumObjects
retain normal mutability. See [container semantics](../explanations/state_tracking.md#Array-containers-with-shared-tracking).

## [Generic tracking and saved samples](@id Generic-tracking-and-saved-samples)

Use [the tracking task](tracking.md) for an executable parameter sweep. The
[shared explanation](../explanations/state_tracking.md#Generic-tracking-and-saved-samples)
defines saved shapes, auxiliary histories and phase alignment.

### [When transports are needed](@id When-transports-are-needed)

- Fixed charge basis or runtime changes in one model: omit transport maps.
- Rebuilt reductions with parameter-dependent upstream eigenvector bases:
  express previous kets in the next basis before comparing overlaps.

Eigenvectors changing or exchanging energy order does not itself change coordinates.
See [coordinate transports](../explanations/state_tracking.md#When-transports-are-needed)
for the map direction, projection loss and complete example.

### [Following a small seed through larger candidate samples](@id Following-a-small-seed-through-larger-candidate-samples)

Use `seed` to follow a small reference set through larger candidate collections;
`keys` names those reference trajectories. `seed_transport` is needed only if the
seed and first sample have different coordinates. See
[seeded tracking](../explanations/state_tracking.md#Following-a-small-seed-through-larger-candidate-samples).

## [Interaction-ramp meaning and ambiguity](@id Interaction-ramp-meaning-and-ambiguity)

A label follows the sampled interaction ramp, rather than the largest final bare
component. Increase sampling density and check label stability near small gaps.
Degenerate eigenvectors have no unique individual labels.

This complete four-state example uses component order `(:q, :r)`, separately
from the three-component illustration above. `dressing=true` enables labels
by default; the build owns the numerical ramp. Here 60 linear samples and global
assignment make that path explicit. Run cells 1–2, then inspect either branch.
The diagnostic describes continuity along the ramp, not a probability that the
label is correct.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Declare the qubit–resonator system</h3>
```

```julia
using QuantumDevices
device = QuantumDevice(
    :labeling,
)
q = add_component!(
    device,
    make_qubit(:q;
        frequency=1.0),
)
r = add_component!(
    device,
    make_resonator(:r;
        frequency=2.0,
        dimension=3),
)
coupling = Interaction(
    :coupling,
    0.01 * q.operators["x"] *
    (r.operators["a"] +
        r.operators["a"]'),
)
options = (;
    method=:global,
    nsteps=60,
    trajectory=identity,
    overlap_threshold=0.7,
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
<h3>2. Build and follow the interaction ramp</h3>
```

```julia
recipe = Recipe(
    device, [q, r];
    states=Dict(
        q=>0:1, r=>0:1),
    interactions=[coupling],
    dressing=true,
    dressing_options=options,
)
model = build(
    device, recipe,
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
<h3>A. Retrieve the labeled eigenstate</h3>
```

```julia
ket = model.states(1, 0)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Inspect label continuity</h3>
```

```julia
eigensystem =
    model.eigensystem
tracking =
    eigensystem.tracking
diagnostic =
    tracking.diagnostics(1, 0)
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

To omit labels for this same declaration:

```julia
unlabeled = Recipe(device, [q, r];
    states=Dict(q=>0:1, r=>0:1), interactions=[coupling],
    dressing=false, dressing_options=options)
```

- `method`: `:quick` by default; `:global` maximizes total squared overlap.
- `nsteps`: 20 by default, including endpoints; `trajectory` defaults to `x^3`.
- `overlap_threshold`: 0.5 by default; flags weak matches, not physical uncertainty.
- `degeneracy_atol=1e-9`, `degeneracy_rtol=1e-10`: energy-degeneracy thresholds.
- `thread_count=1`: independent ramp-sample workers.

Options are validated even when `dressing=false`, and survive capture and saving.
See [ramp semantics and inherited diagnostics](../explanations/state_tracking.md#Interaction-ramp-meaning-and-ambiguity)
for trajectory restrictions, tree dependence and execution details.

Continue with [tracking a sweep](tracking.md) or
[projection and model bases](../explanations/projection.md).
