# Preserve physical parameters and pulse timing across gate workflows

**Status** — Phases 1–4 implemented locally on `dev`. The review baseline is
`9c470b2`, package `0.2.0-alpha`. The review also covered `4a16a39`, which
has the same production source. Local integration and migration checks passed.
The [dependency and performance review](#dependency-and-performance-review)
is recorded below. Hosted CI remains open.

The first priority is a silent change in the drive baseline during calibration.
The next two fixes restore cached model reuse. The fourth makes a compiled pulse
agree with its recipe at the final sample. Ship these independently of dependency
cleanup. Keep the separate SymbolicQuantumTheory migration on its own schedule.

## Evidence and acceptance criteria

| Case | Reproduced on Julia 1.13.2 | Required result |
| --- | --- | --- |
| Replace a calibration model with itself | A drive coefficient supplied as `0.3` at build fell back to its term default `0.0` | The new prepared gate retains `0.3` and gives the same Hamiltonian for the same pulse |
| Reuse an implicit qubit leaf | The existing [generator and adjoint test](../../test/gates/recipes/model_reuse.jl#L101) errored at line 118 because the captured dimension was 2 | Compilation succeeds without another generator call. Explicit mismatches still fail |
| Merge two idle gates | Both compiled at 4.8 GHz. Their sum acquired an explicit 5.0 GHz declaration default and failed compilation | The sum has no frequency override and includes the 4.8 GHz idle Hamiltonian once |
| Sample two consecutive constant pulses | With durations 0.1 and 0.2 and final amplitude 2, the compiled pulse returned 0 at its own duration. The recipe returned 2 | Both return 2 at the declared end. The next representable time returns the sequence offset |

All 364 existing pulse checks passed during review. They missed the fractional
endpoint. The isolated reuse test errored before reaching its numerical
assertions. The [integration record](#integration-and-migration) below also
rechecks the failures from the earlier
[control-map validation record](CONTROL_MAP_GENERALIZATION_PLAN.md).

## Architecture review

| Boundary | Current data flow | Contract to preserve |
| --- | --- | --- |
| Declaration and capture | [Recipe snapshots](../../src/recipes/snapshots.jl) bind device dimensions, scalar defaults and operator scopes. A draft owns editable assignments | A missing dimension in a raw leaf differs from an explicit basis choice. A captured dimension stays fixed |
| Resolution | [Parameter resolution](../../src/recipes/parameter_resolution.jl) discovers identities, visits every occurrence and reconciles terms by physical owner. [Build assignment](../../src/model/parameters.jl) writes node values separately from the full gate result | Build arguments take precedence over downstream, then upstream assignments, then defaults. Shared identities agree. A sibling cannot supply a missing local assignment |
| Numerical preparation | [Gate build](../../src/gates/recipes/construction.jl) requests complete operator words before projection and returns a `PreparedGate` | `model.parameters` covers the static model. `prepared.parameters` also covers gate terms. A gate term never changes reference diagonalization |
| Cached compilation | [Reuse](../../src/gates/recipes/reuse.jl) validates basis, assignments and scopes before reconciling extra terms. [Routing](../../src/gates/recipes/routing.jl) resolves relative baselines once | Omitted assignments inherit the cached point. Explicit conflicts and absent products fail without regeneration. Direct and mapped routing retain their distinct voltage rules |
| Calibration | [Problem construction](../../src/gates/calibration/calibration.jl) optionally replaces the model before capturing coordinates and projections. [Continuation](../../src/gates/calibration/CalibrationResult.jl) uses the same path | Replacement controls the static operating point. Gate-only physical inputs survive. State order, fitted coordinates, native status and historical replay stay independent |
| Composition and registration | [Addition](../../src/gates/composition/merge.jl) checks the two trees and combines terms. [Registration](../../src/gates/repository.jl) moves gate-only assignments to term defaults before sharing a model | Comparing effective values must leave declaration ownership intact. Registration, detachment and addition must preserve physical meaning |
| Pulse execution | [Recipe evaluation](../../src/gates/pulses/overloads.jl) and [compiled evaluation](../../src/gates/pulses/compilation.jl) compute child time separately. [Runtime timing](../../src/gates/pulses/timing.jl) also computes duration and solver stops | Gaps use the sequence offset, adjacent joins belong to the following child, and the last endpoint belongs to the last child. A sequence carrier uses its immediate parent's clock |

**Design decision.** Keep the existing resolver and compiler. Use `Num` identities
throughout. Use `.overrides` for assignments and `.parameters` for values. Limit
new helpers to the decisions below. Keep public signatures, exported names,
struct fields, include order, stored record versions and solver defaults stable.
Retain construction coordinates, ordered products, leakage, phases and the single
frequency-to-angular-frequency conversion. No new dependency, notebook changes,
backend replacement or general recipe rewrite belongs in these fixes.

## Implementation sequence and file layout

Each numbered change should carry its reproducer, implementation and focused
checks in one independently reviewable change. Add testsets to the existing
files named below, already included in [the test runner](../../test/runtests.jl).
All listed functions are internal unless already public. Inputs are borrowed
and outputs independently owned where mutable, except for the existing model
reference and the explicitly identified draft mutations.

### 1. Preserve gate-only inputs during calibration

**Verification on Julia 1.13.2** — Before the fix, replacing the model with
itself changed the baseline from 0.3 to 0 and the active X coefficient from
0.4 to 0.1. After the fix, 20 new regression assertions passed. A separate
run passed 103 checks covering parameter reconciliation, relative controls,
and a former static input becoming gate-only. Eight additional checks passed
for linked coordinates, explicit duration, ownership and invalid prepared
values. These checks used small models without optimization or evolution.

In [calibration.jl](../../src/gates/calibration/calibration.jl#L87) keep the
replacement model's definition, resolved model values and complete product
cache. Copy the missing gate context before calling `_reuse_gate_data`.

| Function | Caller, inputs and result | Validation and effects |
| --- | --- | --- |
| New `_gate_only_values(prepared::PreparedGate, model::NumericalModel)` | Called by `_calibration_model`. Collect identities declared by added terms, subtract the replacement model's keys, and return a fresh `Dict{Num,Number}` from `prepared.parameters` | Fail with the identity if a needed value is missing or nonconcrete. Ignore unrelated old model inputs. No mutation |
| Existing `_calibration_model(prepared::PreparedGate, model::NumericalModel)` | Called by `_calibration_problem` for direct, linked and continued problems. Apply the returned values to the new draft's root overrides alongside `model.parameters`. Return a new `PreparedGate` | Mutate only the draft. Rebind terms, retain control maps and duration policy, recapture, then run existing scope, route and cached-word checks. Keep the replacement context policy and the caller's state safeguards |

The replacement wins for an identity present in both the new model and a term.
If a former model input remains only in a term, preserve its last physical value.
An identity absent from the replacement and every term cannot be carried over
as a hidden baseline. A control that still needs it must fail route validation.
Leave term defaults untouched. Calling calibration without `model=` keeps its
current behavior.

**Tests** — In [parameterization.jl](../../test/gates/calibration/parameterization.jl)
use a two-state qubit and an added X drive. Set its default to 0, build at 0.3
and use a relative pulse of 0.1. Assert the active increment is 0.4 times X in
the retained coordinates, independently of the compiler under test. Compare
same-model replacement and a shifted static frequency. Cover a missing default
supplied at build, a shared model/term identity, a named baseline and a missing
cached word. Check the original recipe and model for mutation.

In [results.jl](../../test/gates/calibration/results.jl) reuse a feasible native
solution fixture for continuation. Assert fitted values, bounds, state order,
duration policy and historical parameters survive. Inspect the prepared
Hamiltonian without running an optimizer. Keep the current rejection of
unlabeled ket transfer without explicit states.

### 2. Restore cached reuse for omitted dimensions

**Verification on Julia 1.13.2** — Before the change, the unchanged adjoint
test failed when comparing an omitted dimension to the captured qubit
dimension of 2. After the change, all 129 checks in the model reuse file
passed, including 27 new checks. The 20 phase 1 regressions passed alongside
them. Another 67 checks passed for changed registered defaults, graph display
and a six-state resonator projected onto two states. JLD2 warned about storing
anonymous functions by name in the existing round-trip test. The round trip
passed in the same process. Fresh-process replay remains an integration check.

Change [reuse.jl](../../src/gates/recipes/reuse.jl#L59) only. Keep device-aware
capture in [snapshots.jl](../../src/recipes/snapshots.jl#L134) so inspection and
registered recipes retain the actual initial dimension.

| Function | Caller, inputs and result | Validation and effects |
| --- | --- | --- |
| Existing `_check_reuse_recipe(recipe, captured::ResolvedRecipe, downstream=Dict{Num,Number}(), known=Set(keys(captured.parameters)))` | Called recursively and from `_reuse_gate_data`. Compare the requesting leaf against `captured.definition`. Return `nothing` on compatibility | Require equal owners. Allow an omitted request to inherit the saved dimension. Require explicit dimensions to match. Retain generator, selection, dressing and inherited-value checks. No mutation, device lookup or matrix generation |

If a historical definition has no recorded dimension, keep the existing
omitted/omitted behavior and reject an explicit request whose equality cannot
be proved. Never infer a leaf dimension from a projected matrix. With
`device=`, capture the request first so a changed live default becomes an
explicit mismatch. Include the owner and both dimensions in the error.

**Tests** — Keep the existing [adjoint test](../../test/gates/recipes/model_reuse.jl#L101)
unchanged. Add raw leaf, nested input, matching explicit dimension, changed
default with a device, incompatible explicit dimension and generator mismatch
cases. Check generator counters on success and failure, `check_endpoints`,
the complex drive matrix and captured graph dimensions. Exercise historical
omissions with a small stored-definition fixture.

### 3. Keep defaults implicit when adding gates

**Verification on Julia 1.13.2** — Before the fix, adding two gates with no
frequency assignment promoted the 5 GHz default into a root override and
blocked reuse at 4.8 GHz. After the fix, all 46 new assertions passed across
composition, branch ownership, registration and detachment. Another 314 checks
passed across independent operating-point and scope probes, existing composition
and registration tests, parameter reconciliation, control baselines and mapped
routing. The composition test's propagation comparison was excluded from this
focused run. No optimization or evolution ran.

In [merge.jl](../../src/gates/composition/merge.jl#L60) separate the values used
to compare two gates from the assignments copied into the result. Preserve the
existing strict rejection of different effective reference values, even when
one source used a default. Preserve explicit assignments equal to defaults.

| Function | Caller, inputs and result | Validation and effects |
| --- | --- | --- |
| New `_merge_resolved_values(recipe)` | Called by `_merge_reference_values` on each source and by addition on the merged gate recipe. Return the resolved identity-to-value mapping including added terms | Use the standard resolver and reject missing sites before comparison. No mutation or numerical construction |
| Existing `_merge_reference_values(a, b)` | Called by gate addition on two `GateRecipe` values. Return the expected union of resolved values for fully captured trees, or `nothing` for the conservative unresolved path | Keep conflict, missing-site and uncaptured-assignment checks. Use the union only for verification. Never write it to an override map |
| New `_merge_explicit_overrides!(dest::Recipe, source::Recipe)` | Called by addition on the left draft and right definition after structural checks. Walk paired `recipe_inputs` in order. Copy right-only explicit assignments at the corresponding occurrence. Return `dest` | Mutate the private draft only. Preserve left assignments. For conflicting local values masked by a common downstream assignment retain the left value. Reject unmasked conflicts with path and identity. Pass inherited assignments through a local recursive visitor |
| Existing `Base.:+(a::QuantumGate, b::QuantumGate)` | Check models and control definitions, compute expected values, merge explicit assignments, coalesce controls and terms, and return an independent working gate with the longer duration | For captured trees resolve the final definition and physical terms again, require every input resolved and compare keys and values with the expected union using `isequal`. Throw before returning on any change. No build or mutation of either source |

Use the existing `resolve_recipe_inputs` and `require_resolved_inputs` for the
final check. Keep identical named endpoints symbolic and leave uncaptured trees
on the existing conservative path. Skip the overlay for both. Preserve default
ownership on added terms, local scope, Boolean versus numeric baselines, mapped
channel collision checks, prefixing and deduplication. Do not move a child
assignment to the root to resolve a conflict.

Use this decision table when reviewing the overlay. A parent assignment is
downstream of the inputs it combines. Compare identities with `isequal`, and
use aliases to report the affected occurrence.

| Left and right declarations | Expected merged behavior |
| --- | --- |
| Both omit a 5 GHz default | Keep both omissions. A cached model at 4.8 GHz remains usable |
| One explicitly assigns 5 GHz and the other inherits 5 GHz | Keep the assignment in its original scope in either operand order. Reject reuse at 4.8 GHz |
| Both assign the same identity on separate contributing branches | Keep both locations and require equal resolved values |
| Both parents assign 5 GHz while their child assignments differ | Keep the common parent value. The private draft retains its masked child declaration |
| A term on the right needs a variable supplied only in an unrelated left branch | Reject the unresolved source before overlay. A valid merged value cannot repair an invalid operand |
| Both reference the same registered name | Keep the name. Resolve it later with the supplied device |

**Tests** — Extend [composition.jl](../../test/gates/composition.jl) with both
operand orders at 4.8 GHz, repeated addition, disjoint drives, an explicit
assignment equal to the 5 GHz default, masked child values, conflicting defaults
and an assignment in the wrong owner branch. Compare the cached matrix against
one idle term plus the two independent drives. Confirm a genuine explicit 5 GHz
assignment still rejects reuse at 4.8 GHz. Check input trees before and after
both successful and rejected merges. In [gate registration](../../test/device/gate_registration.jl)
register and detach the sum, then check the shared model contains no gate-only
keys and term values survive.

### 4. Make exact sequence boundaries consistent

**Verification on Julia 1.13.2** — Before the fix, the compiled waveform
returned 0 instead of 2 at its declared end. A delay of 0.4 also left the
first child active at the 0.5 join and added a spurious stop just before
the end. After the fix, an independent sweep of 336 delay, gap and duration
combinations passed for flat and nested sequences. Another 136 checks passed
for nested carrier clocks and runtime duration changes. Warmed scalar, flat,
nested and mixed child callbacks each allocated zero bytes in the sampled
calls. The mixed case had allocated 1,536 bytes on the review baseline.

All 867 focused assertions passed across the six pulse test files, pulse
persistence, relative controls and gate endpoint preparation. JLD2 warned
about storing anonymous functions by name during persistence checks. These
tests ran in one process without optimization or evolution.

The final time `0.1 + 0.2` is representable as `0.30000000000000004`.
Subtracting the first duration gives `0.20000000000000004`, outside the last
child's window. Use the actual declared endpoint on that branch. A general
tolerance would misclassify a real gap or a sample just beyond the end.

| File and function | Caller, inputs and result | Validation and effects |
| --- | --- | --- |
| [PulseSequence.jl](../../src/gates/pulses/PulseSequence.jl), new `_sequence_contains(t, placement, delay, duration, final_endpoint::Bool)` | Both evaluators pass the original sample time and a function mapping child boundaries into the outer clock. Return whether the child owns the sample | Compare placed boundaries before subtracting any delay. Use a half-open interval except at the final child's exact endpoint. Preserve gaps |
| New `_sequence_time_add(previous, time)` and `_checked_sequence_time_add(previous, time)` | Evaluators and solver stop collection respectively place a child time after a preceding span | An exact zero gap leaves the earlier boundary's precision intact. A positive gap uses ordinary addition in callbacks and checked addition during preparation |
| [overloads.jl](../../src/gates/pulses/overloads.jl), `_pulse_value(p, t, sequence_time, placement=identity)` for pulse and sequence recipes | Recipe calls return the active child's value or sequence offset. Nested calls compose the placement with the parent delay and preceding spans | Test the outer window first. Use the declared duration at its exact end. Retain the immediate parent's clock for sequence-relative carriers |
| [compilation.jl](../../src/gates/pulses/compilation.jl), `_compiled_duration(r::PulseSequenceRecipe, base, selected)` and `_compile_waveform(r::PulseSequenceRecipe, selected=(); base="")` | Pulse compilation and gate bindings return `p -> duration` and `(p,t,s) -> value` closures reading runtime fields | Use the constructor's left-to-right grouping of child delay plus duration for stops and total duration. Apply the same endpoint rule and helper using current fields. No tree reconstruction, path parsing or allocations for timing collections inside callbacks |
| New `_compiled_sequence_value(children::Tuple, p, t, local_time, previous, delay, stop, placement, offset)` | The sequence callback walks compiled children with the original time, parent clock and placement. Return the active child's value or the sequence offset | Traverse the tuple with `first` and `Base.tail` so Julia can specialize on each child. Keep the original three-argument callback available to gate bindings |
| New `_pulse_leaf_stops(p::PulseRecipe, endpoints)` and `_sequence_child_stops(p)` | Collect a leaf's endpoints and validated envelope stops. Recurse through `pulse_tstops` for a nested sequence | Preserve the declared onset type inside a sequence so a later `Float64` duration cannot shift a `Float32` join. Keep the existing array type for standalone pulses |
| [timing.jl](../../src/gates/pulses/timing.jl), `pulse_tstops(p::Union{Pulse,AbstractPulseRecipe}, resolved::NamedTuple)` and [overloads.jl](../../src/gates/pulses/overloads.jl), `pulse_tstops(p::PulseSequenceRecipe)` | Solve preparation and public inspection return sorted unique times | Accumulate child boundaries in sequence-local coordinates, then add the outer delay once. Share the duration grouping above. Keep checked arithmetic at preparation and all interior shape stops |

The same subtraction affected [envelope compilation](../../src/gates/pulses/envelopes/compilation.jl).
A linear last segment returned `1.0000000000000002` at the exact end while
the recipe returned `1.0`. The callback from
`_compile_envelope(e::EnvelopeSequence, base, selected, duration)` now passes
the declared last segment duration to its shape at that endpoint, preserving
segment scaling and interior join ownership.

**Tests** — Extend [sequences.jl](../../test/gates/pulses/sequences.jl) and
[pulse runtime tests](../../test/gates/pulses/runtime.jl). Sample the exact
onset, internal join, gap, last stop, `prevfloat` and `nextfloat` neighbors.
Use distinct sequence and child offsets, nested fractional delays, both carrier
clocks, integer overflow checks and runtime duration edits. Compare the recipe,
compiled pulse, runtime pulse and a reconstructed pulse. In
[gate runtime tests](../../test/gates/recipes/runtime.jl) assert the last stop
equals the effective end, no stop exceeds the gate duration and
`check_endpoints` detects a deliberately nonzero final drive.

## Integration and migration

### Local verification

The baseline checks used an untouched export of `9c470b2` on Julia 1.13.2
with four threads and the same root manifest as the working tree. Its project
hash was `e4fb9ccfe8aaa1f3b936f2bfab40c71f9cf7398f`. The five files implicated
in the earlier control-map review gave 470 passes and four failures. Branch
scope and compact display passed. The four failed assertions expected obsolete
behavior in two areas.

- [Interaction declarations](../../test/symbolics/parameters.jl) and
  [inventory](../../test/device/parameter_inventory.jl) accept defaults through
  the positional argument and the `parameters` keyword. Check default capture,
  precedence, undeclared variables and nonfinite values.
- [Composite recipes](../../test/model/composites.jl) capture named inputs at
  construction. Replacing a registry entry leaves that tree intact. Check the
  original spectrum, fresh alias resolution and rejection of a real cycle.

The three revised files passed all 262 checks with the existing implementation.
The corrections changed test expectations only.

Three [legacy generator cases](../../test/io/generators.jl) also failed on
the untouched revision. Building their fixtures with the current constructors
filled in the leaf dimension before migration. The fixtures now encode the
historical omission explicitly in those three cases. All 42 checks passed
with the original assertions, including rejection of ambiguous defaults
and missing component context. Production migration logic is unchanged.

The [portable workflow fixture](../../test/fixtures/gate_workflows.jl) combines
an explicitly assigned child frequency, two controls and a replacement-model
calibration. The [round trip](../../test/io/gate_workflows.jl) checks schema 6
and the complete inventory. A second Julia process loaded the saved device
and passed 42 checks. They distinguish the fitted coordinate 0.2 from the
edited working value 0.25 and the solution summary 0.4. Continuation retained
the 0.3 baseline, producing an X coefficient of 0.5 for the fitted candidate
and 0.55 for the working gate.

Julia 1.11.8 also loaded the Julia 1.13.2 bundle, passed the same 42 checks
and saved it to a new directory. Julia 1.13.2 read that copy and passed all
42 checks again. Both bundles used schema 6 with native checkpoints disabled.
The root project and manifest stayed unchanged. The Julia 1.11 test environment
was resolved independently from the same project file.

| Local environment | QuantumToolbox | Symbolics | SciMLBase | JLD2 | OptimizationOptimJL |
| --- | --- | --- | --- | --- | --- |
| Julia 1.13.2 | 0.50.0 | 7.46.0 | 3.58.0 | 0.6.7 | 0.4.22 |
| Julia 1.11.8 | 0.52.0 | 7.53.4 | 3.62.0 | 0.6.8 | 0.4.25 |

Full `Pkg.test()` runs with four threads passed on both local Julia versions.
Julia 1.11.8 passed 6,068 checks and Julia 1.13.2 passed 6,075. Neither
reported a skipped backend. Coverage included optimization, evolution, the
86 checks in the new portable gate workflow, legacy migrations and native
checkpoint trust and compatibility checks. Julia 1.13.2 used existing
compiled modules. The runs emitted JLD2 warnings about saving anonymous
functions by name and optimizer warnings for the constrained example.
The local runs used macOS. Hosted Linux CI remains a release check.

Documenter executed examples, doctests, export and cross-reference checks in
an isolated copy of the docs tree. VitePress built the site using the existing
Node dependencies. The four changed guide sections appeared in the rendered
HTML. Full-size tutorials and deployment stayed disabled.

### Migration steps

1. Establish a baseline with the four small reproducers. Record Julia version,
   thread count, revision, dependency resolution and failures. Compare against
   the untouched revision using the same environment. Keep an independent
   expected matrix or scalar in every regression.
2. Deliver changes 1 through 4 separately. Land the dimension fix before final
   composition checks. Preserve current public call sites. Format touched
   functions according to the [code guide](code-style/README.md). Avoid a
   package-wide formatting diff.
3. Check [portable objects](../../test/io/objects.jl), [device replay](../../test/io/device.jl)
   and [inventory](../../test/device/parameter_inventory.jl). Round-trip a merged
   gate and a replacement-model result attached to a gate. Check the portable
   solution summary, fitted coordinates and continuation. Compare effective values,
   assignment locations, pulse endpoints, state order and sampled matrices.
   Verify a fresh process reads the portable bundle. Retain schema 6 and
   supported migrations. Native checkpoints require the existing exact
   [environment fingerprint](../../src/io/device/storage.jl#L185).
4. Never rewrite historical results automatically. Previously lost overrides
   cannot be inferred from a saved zero baseline. Reconstruct an affected
   calibration from its original prepared inputs and explicitly revalidate.
   Recreate old merged gates from their source definitions if implicit defaults
   were promoted. Preserve the old files and explain the changed fractional
   endpoint behavior for recompiled pulses.
5. Update affected docstrings and the guides for [calibration](../src/user_guide/calibration.md),
   [reuse](../src/explanations/model_reuse.md), [gate addition](../src/user_guide/gates.md)
   and [pulses](../src/user_guide/pulses.md). Show one small numerical example
   per changed contract. Leave generated tutorials and notebook state alone.
6. If a change fails its contract, revert that isolated change on the integration
   branch, retain the failing case for diagnosis and rerun dependent checks.
   Never loosen a compatibility guard simply to recover a passing test.

## Dependency and performance review

The [root project](../../Project.toml) went from 37 direct dependencies to 23.
Resolving the existing Julia 1.13.2 manifest removed 61 of 442 entries and
kept all 381 remaining versions unchanged. The audit covered package imports,
dynamic source requirements, tests, benchmarks, CI, guides and local notebook
imports. The [environment refresh instructions](../src/development/contributing.md)
cover optional tooling and preserving the original native checkpoint environment.

| Decision | Packages and rationale |
| --- | --- |
| Remove direct dependencies and compat entries | BenchmarkTools, DimensionalData, JuliaFormatter, Literate, Plots, Revise and UnicodePlots left the root manifest. Literate remains in the [docs environment](../Project.toml). Install development tools separately |
| Remove direct declarations while retaining transitive dependencies | Adapt, Distributed, JSON, NonlinearSolve, Optim, ProgressMeter and Reexport remain in this resolution through other packages. Scripts using `OptimizationOptimJL.Optim` obtain that binding from the backend |
| Preserve root notebook imports | Local notebooks activate the root and directly load OptimizationOptimJL and FiniteDiff. The test target keeps OptimizationOptimJL. The optional finite-difference extension loaded before and after cleanup |
| Preserve package imports | CairoMakie supplies plotting. DifferentialEquations and ADTypes support serialized solver settings. OptimizationNLopt supplies default calibration |

### Measurements

Both environments used the same post-integration source and the same portable
fixture with one transmon, one recipe and one gate. The [load benchmark](../../benchmark/load_device.jl)
ran five times per project on the same Apple silicon Mac with Julia 1.13.2,
one thread and precompiled modules. Each run used a fresh process with startup
files disabled. The two environments alternated which one ran first in each pair.

| Metric | Before, median | After, median | Allocated bytes before | Allocated bytes after |
| --- | ---: | ---: | ---: | ---: |
| Import | 7.139 s | 6.873 s | 719,980,624 | 714,194,368 |
| First portable load | 106.81 ms | 105.97 ms | 7,936,160 | 7,935,152 |
| Repeated load | 5.84 ms | 5.75 ms | 2,218,992 | 2,220,000 |

The timing ranges overlapped for all three measurements. Import allocations
fell by about 5.8 MB. The clearest benefit is the smaller dependency graph.

The [pulse benchmark](../../benchmark/pulse_allocations.jl) used three fresh
processes per project. Each measured 10,000 warmed evaluations of scalar,
flat, nested and mixed carrier pulses. Every public `pulse(t)` case allocated
128 bytes per evaluation in both projects. The compiled waveform callbacks
allocated zero bytes. All corresponding checksums matched. See the
[benchmark instructions](../../benchmark/README.md) to repeat the measurements.

### Validation after dependency cleanup

The earlier full-suite results describe the integrated source before the
dependency changes. Clean projects without manifests resolved on Julia 1.11.8
and 1.13.2 using the locally cached registry and packages. Both loaded the
portable benchmark fixture and activated `OptimizationFiniteDiffExt` with
OptimizationOptimJL 0.4.25. On 1.13.2 a first attempt restricted to existing
caches failed during Makie import. Normal precompilation and a repeat of the
restricted check both passed.

The documentation environment resolved separately and loaded Literate 2.21.1.
A draft build rendered the updated contributor instructions without running
simulations. The [legacy demo environment](../../demo/Project.toml) still pins
QuantumToolbox 0.47, which predates the package's 0.50 minimum. Migrating the
demo's older model API remains a separate task.

On Julia 1.13.2, 1,226 focused assertions passed in the refreshed root
environment. They cover pulse evaluation and persistence, model reuse,
parameter inventory, generator migration, object bundles and the combined
gate workflow. A native checkpoint opened in its original environment.
After the manifest changed, the loader rejected native replay of that file
and still loaded the portable device. The cleanup checks did not repeat
optimizer solves or evolution.

## Verification before release

Focused cases use small fixtures and require no optimization or propagation.
The full suite includes core coverage and additional calibration backends.
Use the commands below to repeat validation.

```sh
julia --startup-file=no --threads=4 --project=. -e 'using Pkg; Pkg.test(test_args=["core"])'
julia --startup-file=no --threads=4 --project=. -e 'using Pkg; Pkg.test()'
julia --startup-file=no --project=docs docs/make.jl
git diff --check
```

- [x] Record a failing baseline and a passing focused regression for each fix.
- [x] Verify direct and linked calibration, fresh and cached compilation, named
      and detached gates, maps, projected products, phase and leakage checks.
- [x] Confirm portable replay and documented native incompatibility handling.
- [x] Run the full suite locally on Julia 1.11 and 1.13 with four threads.
- [ ] Confirm the hosted [CI matrix](../../.github/workflows/CI.yml) passes
      on Linux before release.
- [x] Build normal documentation with examples and doctests after guide changes.
      Leave full-size tutorials disabled. Check links and review the final diff.
- [x] Record dependency changes, environment migration and benchmark results
      separately from the four correctness fixes.
