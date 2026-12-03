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

```mermaid
flowchart TD
    accTitle: Assign dressed occupation labels
    accDescr: Start with upstream product states, turn on the new interaction along a sampled ramp, and follow overlaps to final dressed states.
    product["Product-state labels"] -->|sample interaction ramp| ramp["Eigenstate samples"]
    ramp -->|track_states| dressed["Dressed labels and diagnostics"]
```

A label follows the sampled interaction ramp, rather than the largest final bare
component. Increase sampling density and check label stability near small gaps.
Degenerate eigenvectors have no unique individual labels.

Illustrative continuation for your declared `device` and `components`:

```julia
options = (; method=:global, nsteps=60, trajectory=identity, overlap_threshold=0.7)
recipe = Recipe(device, components; dressing=true, dressing_options=options)
unlabeled = Recipe(device, components; dressing=false, dressing_options=options)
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
