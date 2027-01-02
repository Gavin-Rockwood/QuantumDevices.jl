# Preserve label history across baked evaluations

Status — both milestones implemented. Focused tracking, model, display and
persistence tests passed. The guide examples executed and rendered locally.
The architecture audit below records the behavior before this correction.

Fixed-frame solves now inherit reference diagnostics before sorting. Models from
`build(baked)` expose keyed baking and evaluation diagnostics, and the model
display reports the ambiguity contributed by each phase. The guide pages show
the updated behavior and explain why a fresh build can still follow a different
tracking path. Historical results require rebuilding to recover lost history.

## What went wrong

In `dev/tunable_coupler.ipynb`, each component contributes ten states to a
1,000-state coupled model. The last selection keeps 64 occupations. At flux
0.03 the saved baked evaluation reports zero ambiguous labels and the fresh
build reports two. Two effects can contribute.

1. The fresh build dresses product states at 0.03 along the interaction ramp.
   The baked evaluation starts with dressed labels at 0.0 and matches them at
   full coupling in the captured frame. The paths and projected spaces can
   differ. Even with complete history the counts may differ.
2. The fixed-frame solve currently drops the history that established its
   reference labels. A near-perfect final match can hide an earlier warning.
   The saved counts alone cannot identify which warnings were lost.

### Small regression case

Reproduced locally with two `make_qubit` components at frequencies 4 and 5,
interaction 0.2 X₁X₂, both levels per component, and frequency `a.ν` free
only on the first component's retain. Combine with `nsteps=2` and a deliberately
strict `overlap_threshold=0.99`, then retain both occupation ranges 0:1.
Change the first frequency to 4.00001.

| Build | Ambiguous labels before correction | Minimum squared overlap for (1,0) |
| --- | ---: | ---: |
| Baked defaults | 2 | 0.964238345443 |
| Changed baked | 0 | 0.999999999997 |
| Fresh at changed frequency | 2 | 0.964238345443 |
| Baked defaults again | 2 | 0.964238345443 |

After the fix, (1,0) and (0,1) both retained their original warnings.
The changed build reported two cumulative warnings and zero new ones.
The minimum squared overlap for (1,0) remained 0.964238345443. The new
match alone scored 0.999999999997. A fresh ramp can still give different
results on other models.

## Architecture audit

| Location | Current contract and consequence |
| --- | --- |
| `src/utils/tracking/track_states.jl` and `overloads.jl` | Matching emits rows in reference-key order. The final hop has its own squared overlap. Path minima, log sums and warning flags also appear in the accuracy arrays. Keyed access wraps each array in `TrackedData`. |
| `src/utils/tracking/dressed_states/dressed_states.jl` | `product_tracking_keys` folds selected child diagnostics in tensor order. `composite_eigensystem` merges inherited history before energy sorting. `project_single_eigensystem` slices diagnostics and all accuracy arrays using the selected rows. |
| `src/model/baked.jl` | `bake_stage` captures a reference, including any explicit anchor-to-default transition. `evaluate_branch` reuses an unchanged model, solves in captured coordinates, or rebuilds a changed frame. `fixed_eigensystem` currently sorts the new match immediately. This is where the inherited rows disappear. |
| `src/model/construction.jl` | An explicit projection reference can use the baked machinery even during a direct build. The correction belongs at the fixed solve, independent of the public entry point. |
| `src/model/overloads.jl`, `src/utils/spectral_tools/resonance.jl`, `src/gates/evolution/GateEvolution.jl` | Model printing counts final flags, spectral tools read accuracy flags and gate references copy diagnostics and accuracy. Both representations must agree. |
| `src/io/device/domain.jl` | Schema 7 checks stored fields. Keep existing struct layouts and test optional accuracy data through the real codec and key lookup. |

## Milestone 1 – Correct cumulative diagnostics

Keep public signatures, matching, thresholds, thread settings, projectors,
eigenvectors, energies and labels unchanged. No extra diagonalization, tracking
samples, operator products or comparisons between different bases.

In `src/utils/tracking/dressed_states/dressed_states.jl` implement the following.

- `merge_label_diagnostic(a::LabelDiagnostic, b::LabelDiagnostic)::LabelDiagnostic`
  returns the smaller minimum overlap, sum of cumulative log overlaps and
  separate logical ORs of low overlap and degeneracy. Preserve negative
  infinity for zero overlap. Derive ambiguity from the two flags. Each stage
  owns its threshold, so never reclassify earlier minima. Use this pure helper
  in both `product_tracking_keys(models, selections)` and
  `inherited_diagnostics(result, inherited)`.
- `inherited_diagnostics(result, inherited)::TrackingResult` checks one
  inherited row per tracked key before iterating. Return a new result with
  merged diagnostics and the five matching cumulative accuracy arrays. Keep
  `accuracy.overlaps`, indices, saved steps and total steps local to the solve.
  Preserve all other data and leave inputs untouched.
- `inherit_reference_diagnostics(result::TrackingResult, reference::TrackingResult)::TrackingResult`
  requires tracked inputs and identical ordered keys. Rely on the existing
  unique-key contract. Fail with `ArgumentError` on a key mismatch and
  `DimensionMismatch` on inconsistent lengths. Pass the reference diagnostic
  rows to `inherited_diagnostics`. Never join by sorted energy rank.

In `src/model/baked.jl`, keep `fixed_eigensystem(reference, H; options, tracking_threads)`
and its untracked early return. After `track_states`, call the reference helper
with `reference.tracking` **before** `energy_ordered_tracking`. Return the same
`DressedStates` interface to `assemble_baked_frame`. A fixed parent already has
its child history in its reference. Do not fold those children a second time.

## Milestone 2 – Explain where warnings arose

Expose a single optional per-row accuracy array on tracked results from
`build(baked)`. Keep `model.labeling.diagnostics(key)` cumulative.
`model.labeling.accuracy.phases(key)` returns a named tuple with `baking`
and `evaluation`, each a `LabelDiagnostic` or `nothing` for an absent phase.
Absence means that phase contributed no diagnostic. A successful match has
a diagnostic even when no flags are set. Legacy and ordinary direct results
can omit `phases`. Check availability with `hasproperty`.

| Stage | Baking contribution | Evaluation contribution |
| --- | --- | --- |
| Cached result | Entire stored history, including explicit anchors | Absent |
| Changed fixed solve | Entire stored reference history | New match only |
| Adaptive product | Selected child baking histories | Selected child evaluations plus the new ramp |
| Pure selection | Slice the same rows | Slice the same rows |
| Skipped solve | No additional event | No additional event |

An adaptive rebuild discards the obsolete parent ramp. Symbolic continuations
count the terminal solve once. Disabled labeling still yields `nothing`.
Each public evaluation starts from the baked defaults, independent of previous
calls. The cumulative result from milestone 1 remains authoritative.

### Internal changes

Keep the helpers in the existing dressed-state file until their size warrants
a separate include. All helpers below return new data without mutating the cache.

1. In `src/model/baked.jl`, pass `split_diagnostics=true` from
   `build(baked::BakedRecipe; ...)` into `evaluate_branch(branch, node; solve,
   dressed_threads, tracking_threads, split_diagnostics=false)`. Forward through
   recursive calls, `symbolic_chain_records`, `assemble_baked_frame` and
   `fixed_eigensystem`. Internal baking and direct construction default to
   false. Preserve the existing model/frame-change pair and the no-solve path.
2. Add `with_phases(result::TrackingResult, rows)::TrackingResult` to validate
   single-sample row count and merge a typed vector of phase tuples into
   accuracy. Add `cached_phases(model::NumericalModel)::NumericalModel` in
   `src/model/baked.jl` to wrap tracked cached results with baking-only rows.
   Reuse underlying arrays until the existing public defensive copy. For fixed
   solves against the cache, pair reference and local diagnostics before
   sorting. A continuation can instead receive a freshly evaluated upstream
   model. If that reference already carries phases, preserve its baking rows
   and merge the local match into its evaluation rows. The existing
   permutation and selection maps then carry phases with their keys.
3. In the dressed-state file add `merge_phase(a, b)` returning the present
   diagnostic if one is absent, otherwise folding both with the milestone 1
   helper. Extend `product_tracking_keys(models, selections; split_diagnostics=false)`
   to accumulate both phases in the existing tensor loop when enabled.
   Update `prepare_product_dressing(models, selections, dimensions; split_diagnostics=false)`
   and its callers to carry the optional rows alongside inherited diagnostics.
   In `composite_eigensystem(recipe, models, selections, initial, interaction,
   reference; dressed_threads, tracking_threads, split_diagnostics=false)`
   append the local ramp to evaluation before sorting. Keep ordinary builds
   free of phase allocations. Audit all positional destructuring at this step.
4. In `src/model/overloads.jl` add `phase_counts(tracking::TrackingResult)`
   returning optional per-phase ambiguous counts for the retained rows.
   The plain-text model display keeps the cumulative headline and adds a
   breakdown only where available. Distinguish absent phases from zero flags.
   Count each key once per phase and once in the union. Phase counts can overlap.

## Verification and rollout

- `test/model/baked.jl` — add the four-state failing case first. Check unchanged
  and shifted builds, explicit anchors, suppressed solves, symbolic chains,
  untracked results, repeated A/B/A calls and one versus two tracking workers.
  Verify the original cache, Hamiltonian, eigenpairs up to phase, indices and
  selected keys are unchanged by diagnostic merging.
- `test/utils/tracking/dressed_states/dressed_states.jl` — force a rank swap,
  wrong key order, wrong lengths, degeneracy alone, threshold equality,
  zero overlap, warnings in either or both phases and different stage thresholds.
  Compare every cumulative accuracy field with keyed diagnostics. Check log sums
  to catch double counting even when flags agree.
- `test/model/projection.jl` — test reordered subsets, mixed cached and
  evaluated children, and an adaptive parent that replaces its old ramp.
  Verify skipped stages do no extra product work.
- `test/display/models.jl` and `test/io/values.jl` — check overlapping counts,
  absent phases, gate reference copies, keyed round trips with and without
  phases and legacy reads. Verify schema 7 supports the exact optional vector
  type before shipping milestone 2. If unsupported, add an explicit versioned
  codec and migration tests before enabling persistence of phase data.
- Run focused tests, then the package suite with multiple Julia threads and
  the two executable guide pages. No large notebook build is required.

Ship milestone 1 with a behavior-change note. Existing calls require no edits.
Rebuild from source recipes to recover missing historical diagnostics in saved
results. Replace the current limitation in [Recipes with Macros](../src/user_guide/recipes_with_macros.md)
and [Tracking](../src/user_guide/tracking.md) when the fix lands. Add the
phase accessor example with milestone 2. Keep the explanation of distinct
tracking paths in both releases.
