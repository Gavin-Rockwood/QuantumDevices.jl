# State identity, coordinates and tracking

Tracking follows overlap continuity when energy ranks change. Start with the
[tracking task](../user_guide/tracking.md); use this page for matching assumptions
and changing-coordinate calculations.

## Construction coordinates and physical labels

- `model.eigensystem` organizes final energies and states as `DressedStates`.
  Its immutable `.components` tuple defines occupation-key order.
- Keys are complete zero-based energy-level tuples. Grouped inputs precede
  automatic inputs, recursively flattened; retained keys are not renumbered.
- `stateindex` returns zero-based energy rank, not a coordinate index.
  `model.energies(key)` returns the corresponding energy in E/h units.
- States, H and cached operators share construction coordinates, so
  `H * state ≈ energy * state`. Use coordinate kets only when H is diagonal.

These lookups continue a built model ordered `(:q1, :coupler, :q2)`:

```julia
model.energies(1, 0, 0)       # occupation lookup, equivalent to ((1,0,0))
model.states(1, 0, 0)         # eigenvector in model construction coordinates
model.energies[1:5]           # ordinary one-based energy-ordered slice
model.eigensystem.components
```

See [projection and bases](projection.md) for leaf, composite and pure-reduction
coordinates. Diagonalization does not rotate stored operators.

- Pure reductions inherit labels/diagnostics without a new ramp or eigensolve.
- Other builds eagerly provide eigensystems; no general lazy interface exists.
- Known diagonal product stages reuse energies and kets. Projectors are transient;
  no duplicate dense basis map is retained.

## Array containers with shared tracking

- `TrackedData` wrappers are immutable; their arrays and QuantumObjects have
  ordinary mutability. No assignment forwarding or deep immutability is promised.
- Ordinary indexing is one-based. Slices, `copy`, `collect`, broadcasts and
  arithmetic yield editable arrays; views follow normal AbstractArray behavior.
- All related wrappers share `.tracking`. The owner stores immutable `.keys`
  and `.saved_steps`, plus `.total_steps`.

Continuing the same model:

```julia
model.states.tracking === model.energies.tracking
model.eigensystem.tracking.keys
model.eigensystem.tracking.accuracy.minimum_overlaps(1, 0, 0)
model.eigensystem.tracking.diagnostics(1, 0, 0)
```

- `model.spectrum` remains an energy-array compatibility alias.
- `model.labeling` aliases the tracking owner when available; prefer
  `model.eigensystem` in new code.
- With `dressing=false`, ordinary indexing works, occupation lookup errors,
  keys are empty, and accuracy/final diagnostics are `nothing`.

## Generic tracking and saved samples

Illustrative continuation: the three histories below contain candidate-indexed
samples from your sweep.

```julia
result = track_states(state_history;
    keys=(:left, :right),
    other=(energies=energy_history, tags=tag_history),
    save_steps=:all)
result.states(:left)
result.other.energies(:left)
result.other.tags(:left)
```

- Inputs: normalized QuantumToolbox kets; later samples may have extra candidates.
- `keys`: unique stable hashable labels, default `(0,), (1,), …`.
  `result.states(0)` abbreviates `result.states((0,))`.
- `other=(;)`: auxiliary histories follow assignments and preserve element types.
  Only finite real `energies` enable energy-degeneracy checks.
- `save_steps=:all`: also accepts `:end` or nonempty, strictly increasing one-based
  indices. Every sample is processed, including unsaved intermediates.
- Multiple saved samples: key rows, sample columns. One sample: vectors, with
  scalar keyed lookup instead of a row history.

Continuing those histories:

```julia
final = track_states(state_history; other=(energies=energy_history,), save_steps=:end)
final.states(0)                    # one QuantumObject
final.other.energies(0)            # one energy
final.accuracy.minimum_overlaps(0)
final.saved_steps
```

### Assignment and phase

This complete two-state example swaps candidate order and changes one ket phase
while keeping a fixed coordinate basis. Run cells 1–2, then any inspection branch.
The tracker owns assignment and phase alignment; inputs remain unchanged. The
left trajectory has zero-based indices `[0, 1]` and zero energy at both samples;
sample indexing remains one-based. No coordinate transport is needed.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Supply fixed-basis candidate histories</h3>
```

```julia
using QuantumDevices
using QuantumToolbox: basis
history = [
    [basis(2, 0),
        basis(2, 1)],
    [-basis(2, 1),
        basis(2, 0)],
]
energy_history = [
    [0.0, 1.0], [1.0, 0.0],
]
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Track identity and align phases</h3>
```

```julia
result = track_states(
    history;
    keys=(:left, :right),
    other=(;
        energies=
            energy_history,
    ),
    method=:global,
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
<h3>A. Inspect assignments and aligned states</h3>
```

```julia
indices = result.indices(
    :left,
)
states = result.states(:left)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Inspect continuity and assigned energies</h3>
```

```julia
accuracy = result.accuracy
minimum_overlaps =
    accuracy.minimum_overlaps(
        :left,
    )
energies =
    result.other.energies(
        :left,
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

- `method=:quick`: visit references in order and choose the best available
  candidate; candidate order breaks ties.
- `method=:global`: maximize total squared overlap over the whole assignment.
- Both align selected ket phases without mutating inputs. Auxiliary values are
  reordered, never phase-transformed.
- Without a seed, the first sample is the identity assignment.

### Read diagnostics

- `overlaps`: matched squared magnitudes.
- `minimum_overlaps`: weakest match along the processed path.
- `cumulative_log_overlaps`: log product of matched squared overlaps.
- `low_overlap`, `degenerate`, `ambiguous`: warnings to inspect label continuity.
- Cumulative fields include unsaved samples. `.diagnostics` covers the entire
  input path even if the last saved sample is earlier.

These quantities depend on sampling. They are neither label-correctness
probabilities nor fidelity to a fixed reference state.

### When transports are needed

| Calculation | Coordinate map? |
| --- | --- |
| Sweep in one fixed charge/Pauli basis | Omit maps |
| Runtime flux changes in one fixed model | Omit maps |
| Independently rebuilt leaves with the same charge basis | Omit maps |
| Rebuilt reduction using flux-dependent upstream eigenvectors | Supply basis maps |

For example, retaining the lowest five upstream eigenvectors at each flux changes
what a ket's coordinates mean. Equal dimensions do not establish equal bases;
changing eigenvectors or energy ranks in a fixed basis needs no transport.

With orthonormal embeddings into one common physical basis:

```math
T = B_{\mathrm{new}}^\dagger B_{\mathrm{old}}.
```

- `transports[i]`: QuantumObject map from sample i to i+1; supply N−1 maps
  for N samples. Include identity maps for unchanged transitions.
- `seed_transport`: separate map from seed coordinates into sample 1.
  Omit it when those coordinates agree; it requires `seed`.
- Different retained subspaces cause projection loss. Transported references
  are not renormalized, so overlap diagnostics retain that loss.
- Maps convert coordinates; they are neither propagators nor assignments.
  Callers supply them: models retain no general global embedding or automatic
  cross-model transport/relabeling.

This complete example reverses the second sample's coordinate basis. The same
physical state has coordinates `[1, 0]` first and `[0, 1]` second:

```julia
using QuantumDevices
using QuantumToolbox: Qobj, basis
swap_coordinates = Qobj([0.0 1.0; 1.0 0.0])
history = [
    [basis(2, 0), basis(2, 1)],
    [basis(2, 0), basis(2, 1)],  # coordinates in the reversed physical basis
]
result = track_states(history; keys=(:physical0, :physical1),
    transports=[swap_coordinates])
@assert result.indices(:physical0) == [0, 1]  # zero-based candidate indices
@assert result.states(:physical0)[2] ≈ basis(2, 1)
```

Continuing the complete reversed-coordinate example immediately above (including
its `QuantumDevices` and `QuantumToolbox: Qobj, basis` imports), the independent
inputs join at cell 3. Run A and B before cell 3, then cell 4. The resulting
indices are `[0, 1]`; the map converts previous coordinates into the next sample.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<div class="qd-code-flow__branches qd-code-flow__branches--join">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Supply reversed-coordinate samples</h3>
```

```julia
history = [
    [basis(2, 0),
        basis(2, 1)],
    [basis(2, 0),
        basis(2, 1)],
]
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Supply the coordinate map</h3>
```

```julia
swap_coordinates = Qobj([
    0.0 1.0
    1.0 0.0
])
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
<h3>3. Track with both histories and map</h3>
```

```julia
result = track_states(
    history;
    keys=(
        :physical0,
        :physical1,
    ),
    transports=[
        swap_coordinates,
    ],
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
<h3>4. Inspect the physical trajectory</h3>
```

```julia
indices = result.indices(
    :physical0,
)
```

```@raw html
</section>
```

```@raw html
</div>
```

### Following a small seed through larger candidate samples

A normalized `seed` supplies step-zero references. Follow its m trajectories
through samples with n≥m candidates; candidate counts may vary.

Illustrative continuation for candidate/energy histories from a 125-state sweep:

```julia
using QuantumDevices
using QuantumToolbox: basis
seed = [basis(125, i) for i in 0:3]
result = track_states(candidate_history;
    seed,
    keys=(:reference0, :reference1, :reference2, :reference3),
    other=(energies=energy_history,),
    save_steps=:all,
    tracking_threads=4)
result.states(:reference0)
result.indices(:reference0)  # zero-based candidate indices at saved samples
```

- `keys` must match the seed count; omitted keys use occupation tuples.
- Match seed→sample 1, then use each selected, phase-aligned collection for
  the next match. Only selected trajectories are retained; inputs stay unchanged.
- `total_steps` excludes the seed; `save_steps=[1]` means the first supplied
  sample. Auxiliary histories need no seed entry.
- First-sample accuracy includes the seed match and any projection loss.
- `seed_transport` and consecutive `transports` are independent; neither
  renormalizes references.

## Interaction-ramp meaning and ambiguity

- Leaves label their local energy levels with singleton occupation tuples.
- At each combine, product labels follow only the new interaction in `H0 + g V`;
  child eigenstates already contain upstream interactions.
- Labels follow that sampled ramp, not largest final bare character. A labeled
  parent requires labeled upstream composites.

Illustrative continuation for your `device` and `components`:

```julia
options = (;method=:global, nsteps=60, trajectory=identity, overlap_threshold=0.7)
recipe = Recipe(device, components; dressing=true, dressing_options=options)
unlabeled = Recipe(device, components; dressing=false, dressing_options=options)
```

Default `dressing_options`:

- `method=:quick`; `nsteps=20`, including endpoints; `trajectory=x -> x^3`.
- `degeneracy_atol=1e-9`, `degeneracy_rtol=1e-10`.
- `overlap_threshold=0.5`; `thread_count=1`.

Restrictions and interpretation:

- `dressing` is Bool; options are a NamedTuple merged over defaults.
  Unknown names/invalid scalar values error even when dressing is disabled.
- Enabled builds validate finite, nondecreasing trajectory samples in `[0,1]`,
  with exact endpoints. Samples are transient, not stored on the recipe.
- Zero new interaction uses one final match with known diagonal product data,
  without another eigensolve.
- Degeneracy means `abs(Ei-Ej) ≤ atol + rtol*max(abs(Ei),abs(Ej))`.
  Individual labels there are nonunique; no subspace mixing/adaptive retries occur.
- Minimum overlaps, cumulative logs and ambiguity propagate through the tree.
  Cumulative logs depend on preparation history, recipe tree and sampled path.
- Final dressed rows/keys/data are energy-ordered. Generic tracker key order
  and recipe energy-index selections are unchanged.
- Options survive drafts, capture and saving, including disabled dressing.
  Callables retain identity and can close over mutable external state.
- Recipe `dressing` options replace the old `labeling` keyword;
  `model.labeling` remains a compatibility property.

## Tracking workers

Use the [execution settings](../user_guide/tracking.md#Choose-execution-workers)
for build-level worker counts. Parallel execution preserves ordered assignments
and phase alignment, without changing Julia or BLAS thread settings.

- Unseeded tracking computes adjacent overlap pairs, then bridging pairs.
  Matching/diagnostics consume them chronologically.
- Scratch is task-owned, not tied to thread IDs. Packing buffers and in-place
  overlap matrices are reused safely under task migration.
- Bounded windows hold at most twice the worker count in overlap matrices,
  plus the selected-row matrix; no full-history dense overlap cache is retained.
- Serial quick matching considers only available candidates. Parallel dense
  overlaps may cost more time/memory for small histories or many unused candidates.
- Seeded transitions are sequential; workers split candidate columns within
  each transition. Four references against 125 candidates use a 4×125 matrix.
- Results agree within tolerance; individual near-degenerate vectors may differ.
  BLAS competition and workload determine speedup.
