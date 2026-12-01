# Documentation rebuild plan

Status: proposed full-site migration, audited 2026-12-01. The local
[documentation style guide](documentation-style/README.md) is the first delivered
step; the site rebuild below remains to be implemented and verified. This is a
documentation-only plan: no new public functions, dependencies or numerical
behavior are required. The intended first reader is a physicist who knows basic
Julia but not this package's internal architecture.

## Scope and current audit

The active architecture has two build paths: a captured `Recipe` is built into a
`NumericalModel`; a `GateRecipe` adds controls and terms to a model definition and
is built into a `PreparedGate`, then `evolve` produces a `GateEvolution` for
interpretation. A numerical model need not preexist the gate definition.
Calibration is a separate branch that takes a physical gate, target and
parameterization and returns a candidate with optimizer status for validation.
Active source and tests, rather than historical examples, define each contract. Readers
need to learn why these boundaries help their calculation, not memorize types.

The current `docs/make.jl` navigation puts a flat, broad user guide before the
two advanced tutorials. Its “First model and gate” link opens a page titled
“Build and compose recipes”: three transmons, nested recipes and retained-state
choices appear before any gate evolution. The first workflow diagram combines
multiple conceptual levels, while adjoining snippets assume `controls`, `terms`
and `computational_states`. A new reader cannot reproduce that path unaided.

`gate_recipes.md` introduces complete-product caches and upstream truncation
constraints before its first complete physical example. Ownership, reuse,
fingerprints and capture details occupy substantial portions of the gate and
persistence material. These are real contracts to retain, but they obscure the
first successful build/evolve/save tasks. Several diagrams combine object roles,
operations and method signatures in large boxes. The existing embedded Mermaid
pipeline is suitable; the authoring and rendered legibility need work.

The current gates page already supplies a useful small zero-idle qubit X rotation
and population interpretation. Reuse that verified source structure for the first
tutorial rather than inventing a circuit API. Keep coupled-model examples for the
next tutorial. Existing conventions and projection pages provide canonical
physical definitions; strengthen links instead of duplicating them everywhere.

## Target learning path and navigation

1. **Start:** install, run one qubit rotation, interpret populations and fidelity.
2. **Tutorials:** build a coupled model, then the two full physical workflows.
3. **Task guides:** shape controls, evolve/inspect, update parameters, calibrate,
   register/detach and save/load; advanced analysis follows the common tasks.
4. **Explanations:** units, frames, bases/projection, ownership/reuse and tracking.
5. **API reference:** exact supported signatures grouped by domain.
6. **Development:** extensions, authoring and execution/build workflow.

Keep existing useful URLs where possible. `user_guide/` may remain the physical
directory while navigation calls it “Task guides”; a directory rename has no
reader benefit by itself. Tutorials and guides state prerequisites and finish
with an interpreted result plus a next task. No page should require reading every
previous task guide. The overview owns the short vocabulary: recipe (definition),
model (numerical Hamiltonian/states), gate recipe (physical control definition),
prepared gate (captured reference model, controls and parameter values), result (recorded evolution
or calibration outcome, qualified by kind).

## Complete page disposition and target file map

Paths below are relative to `docs/src/`. Every current `PAGES` entry is accounted
for; retain unique material when splitting pages. “Rewrite” means reorganize and
verify the content, not erase its advanced contracts.

| Current page | Disposition and target | Entry → exit / prerequisites |
| --- | --- | --- |
| `index.md` | Rewrite landing purpose and two clear entry links; coordinate homepage metadata in `.vitepress/config.mts` | New visitor → first calculation or API |
| `getting_started/overview.md` | Retain installation; rewrite concise conceptual map and glossary | Basic Julia → installed environment and object roles |
| `getting_started/quickstart.md` | Rewrite as complete qubit model, control, evolution and result; migrate nested recipe example to `tutorials/coupled_models.md` | Installation → interpreted X rotation |
| `getting_started/workflow.md` | Split into small workflow figures; move sharing/reuse and saving detail to their canonical tasks | First calculation → understand each transition |
| `user_guide/symbolics.md` | Rewrite task-first Hamiltonian declaration; retain compiler restrictions in reference/explanation links | Simple model → declare a physical term |
| `user_guide/components.md` | Retain constructors/convergence tasks; move custom extension internals to development links | First model → choose component and construction cutoff |
| `user_guide/models.md` | Rewrite build/truncate task; link `tutorials/coupled_models.md` and projection explanation | Component declarations → coupled numerical model with stated basis |
| `user_guide/pulses.md` | Retain useful shape plot; organize shape, placement, clock and composition tasks | Time/frequency conventions → plotted physical coefficient |
| `user_guide/gate_recipes.md` | Rewrite complete physical control example first; move cache constraints to `explanations/model_reuse.md` | Model/pulse → prepared physical gate |
| `user_guide/control_maps.md` | Retain advanced voltage-map task with input units and measured-data assumptions | Physical controls → interpreted voltage/flux/frequency conversion |
| `user_guide/gates.md` | Retain evolution/selected-column tasks; extract first rotation for quickstart and registration for new ownership task | Prepared gate → populations, matrix, leakage and phases |
| `user_guide/calibration.md` | Rewrite one native/default fit first; separate backends, continuation and symbolic paths as later sections | Gate + target → candidate, status and explicit validation |
| `user_guide/floquet.md` | Retain advanced task; clarify resonance/Stark output and frame assumptions | Driven model → modes/resonance estimate with limitations |
| `user_guide/parameters.md` | Retain scoped input/update tasks; link ownership and parameter reference | Existing recipe/gate → deliberate changed working definition |
| `user_guide/tracking.md` | Rewrite physical sweep task; link shared tracking semantics | Eigensystem samples → continuous state identification |
| `user_guide/state_labeling.md` | Split task examples from `explanations/state_tracking.md`; preserve transport and ambiguity content | Tracking task → dressed labels and confidence/ambiguity interpretation |
| `user_guide/persistence.md` | Rewrite basic device and standalone-object save/load first; retain codecs/migrations later and link ownership | Working object → independently reloaded supported bundle |
| `tutorials/transmon_resonator_control.md` | Regenerate only from `docs/examples/tutorials/transmon_resonator_control.jl`; reorganize its narrative and opt-in cost statement | Coupled-model tutorial → physical controlled-device analysis |
| `tutorials/tunable_coupler_control.md` | Same, source `docs/examples/tutorials/tunable_coupler_control.jl`; preserve existing generated-page edits pending reconciliation | Coupled-model tutorial → interpreted coupler-control workflow |
| `explanations/conventions.md` | Retain canonical units, tensor order, frame and metrics; add stable anchors | First example → physical interpretation shared across tasks |
| `explanations/projection.md` | Retain canonical construction/energy/retained bases and complete products | Model task → understand safe projection and truncation |
| `resources/api.md` | Rewrite concise reference index by shared interface and domain | Known task/type → canonical API contract |
| `reference/symbolics.md` | Retain strict API coverage; organize identities, expressions and compilation | Hamiltonian task → exact symbolic contracts |
| `reference/models.md` | Retain coverage; separate components, device and model recipe/build groups | Model task → inputs, mutation and numerical outputs |
| `reference/gates.md` | Retain coverage; group pulses, preparation, evolution, metrics and calibration | Gate task → exact supported interface |
| `reference/tracking.md` | Retain coverage; connect tracking/path APIs to task and explanation | Tracking task → exact algorithm/container contracts |
| `reference/spectral_tools.md` | Retain coverage and link Floquet/spectral task | Analysis task → exact spectral inputs/outputs |
| `reference/persistence.md` | Retain coverage with mutation/filesystem effects and migration links | Save/load task → exact bundle contracts |
| `development/extensions.md` | Retain custom component/envelope/backend boundaries; link current source ownership | Contributor → supported extension path |
| `development/contributing.md` | Retain current build/cache/deploy mechanics; link local authoring standard and distinguish visual from execution checks | Author → reproducible appropriate validation |

Additional target pages:

| New path | Purpose and prerequisites |
| --- | --- |
| `tutorials/coupled_models.md` | Move/rework existing quickstart's unique hierarchical composition content after a simpler coupled model; first tutorial and projection basics |
| `user_guide/gate_ownership.md` | Register/share/detach working definitions using one complete example; gate task first; explain returned copy versus mutation |
| `explanations/model_reuse.md` | Compatible model reuse, complete-product caches and captured versus working definitions; model and gate tasks first |
| `explanations/state_tracking.md` | Tracking identity, transports, dressed-state ramps and ambiguity; tracking task first |

Unlisted files need explicit disposition too:

- `user_guide/pulse_layer.md`: compare with `pulses.md`, migrate unique material
  and preserve a compatibility link/stub if it has inbound links. Do not publish
  two competing pulse tutorials.
- `user_guide/tomography.md` and `reference/tomography.md`: currently historical
  API material, with removal notices. Preserve their historical status and useful
  migration links; do not put removed APIs into normal navigation or resurrect
  them through examples. Check source exports before describing any replacement.
- `version-unavailable.md`: retain functional version fallback behavior.
  Audit `version-unavailable 2.md` and `docs/backups/spectral_tools 2.md` for unique
  content and references before any cleanup. Cleanup is outside this first stage.
- Local authoring guides stay under `docs/development/`, with short links from
  AGENTS.md, the project guide and code guide; they do not become physics tutorials.

## Existing API contracts the examples must demonstrate

No function additions or signature changes are planned. The following are existing
interfaces, not pseudocode for a replacement API. Optional keyword lists below
show the relevant public boundary; read the linked source for full details.

| Existing signature / source | Inputs, output, caller and side effects to explain | Validation evidence |
| --- | --- | --- |
| `build(device::QuantumDevice, recipe::Union{Recipe,Symbol}; parameters=Dict{Num,Number}(), dressed_threads=nothing, tracking_threads=missing)` in [model construction](../../src/model/construction.jl) | Device context + captured recipe/operating values → fresh `NumericalModel`; model tutorial caller; numerical construction/eigensystem work, no implied eigenbasis rotation of leaf operators | `test/model/construction_basis.jl`, `projection.jl`, `reductions.jl`, `validation.jl` |
| `GateRecipe(model_recipe::Union{Recipe,Symbol}; controls=Control[], terms=Interaction[], duration=nothing, metadata=(;))` in [GateRecipe](../../src/gates/recipes/GateRecipe.jl) | Physical model definition + coefficients/terms → gate definition; gate task caller; explain automatic/explicit duration and symbolic control identities | `test/gates/recipes/runtime.jl` |
| `build(device::QuantumDevice, gate::GateRecipe; parameters=Dict{Num,Number}(), dressed_threads=nothing, tracking_threads=missing)` in [gate construction](../../src/gates/recipes/construction.jl) | Device + definition → `PreparedGate` with captured model, terms and values; first tutorial/gate task caller; numerical work and capture, no closure-state freezing guarantee | `test/gates/recipes/model_reuse.jl`, `runtime.jl` |
| `evolve(prepared::PreparedGate; free_parameters=(), params=nothing, states=nothing, saveat=nothing, tstops=Real[], herm_check=1e-9, remove_vacuum=false, energy_shift=0, kwargs...)` in [evolution](../../src/gates/evolution/evolve.jl) | Prepared Hamiltonian and solver/output options → `GateEvolution`; first tutorial caller; solver work, internal `2π`, full retained-space dynamics, optional selected input columns | `test/gates/evolution/evolution.jl`, `vacuum.jl` |
| `unitary(result::GateEvolution; step=length(result.times))` and `gate_matrix(result::GateEvolution; states=nothing, output_states=nothing, step=length(result.times))` in [retrieval](../../src/gates/evolution/retrieval.jl) | Recorded evolution → full propagator or ordered projection; interpretation task caller; selected-column results reject `unitary`/new input selection, leakage is not renormalized away | `test/gates/evolution/evolution.jl` |
| `add_gate!(device::QuantumDevice, gate::QuantumGate)`, with path overload, in [gate repository](../../src/gates/repository.jl); `detach(device::QuantumDevice, gate::QuantumGate)` in [detach](../../src/gates/detach.jl) | Working gate registration mutates device/supplied gate; detach returns an independent embedded copy, not deletion; ownership task caller; preserve existing overloads and conflict checks | `test/device/gate_registration.jl` |
| `save(device::QuantumDevice; path=pwd(), overwrite=false, code_sources=Dict(), native_checkpoint=false)` and `load(folder::AbstractString; allow_code=false, load_native=false, trusted_native=false, migration_report=nothing)` in [device IO](../../src/io/device/device.jl) | Working device → filesystem bundle → reconstructed object; persistence task caller; explicit file writes, overwrite and code/native opt-in policies | `test/io/device.jl`, `transactions.jl`, `safety.jl` |
| `save(gate::QuantumGate; path=pwd(), overwrite=false, code_sources=Dict(), native_checkpoint=false)` in [object IO](../../src/io/device/objects.jl) | Independent supported gate → standalone bundle; explain detaching registered named definitions before independent use; no implicit calibration/evolution | `test/io/objects.jl`, `test/gates/calibration/results.jl` |

For calibration, inspect [evaluation](../../src/gates/calibration/evaluation.jl),
[parameterization](../../src/gates/calibration/parameterization.jl),
[CalibrationResult](../../src/gates/calibration/CalibrationResult.jl) and
[QuantumGate](../../src/gates/calibration/QuantumGate.jl) when revising examples.
Retain the existing `CalibrationProblem`/`solve` interface; confirm actual overloads
and backend keywords before publishing runnable code. Inputs are a physical gate,
target/reference and parameterization; output preserves candidate and native
optimizer status. Solving is costly and is not evidence of success by itself.
Use `test/gates/calibration/{calibration,results,sciml,backend_integration}.jl` as
contract evidence, not as instructions to run every backend for a prose change.

## Migration sequence and acceptance

### Phase 0 — establish the authoring contract

Deliver this plan and the adjacent unified style guide. Add short discoverability
links to AGENTS.md, PROJECT_GUIDE.md and code style. Review local links, active
source pointers and diff hygiene only. Do not edit generated tutorials, package
source, physical setup or runtime settings as part of this phase.

### Phase 1 — the smallest complete first experience

Rewrite quickstart using the existing small qubit workflow; include all imports,
one complete code path, output and interpretation. Move its unique coupled recipe
content to the new tutorial before replacing it. Revise overview/home/navigation
and simplify workflow figures. Add task prerequisites and next links. Acceptance:
a first-time reader can build, evolve and interpret one result without hidden
variables, internal cache knowledge, a long tutorial run or an invented API.

### Phase 2 — common task guides

Rework models, components, symbols, pulses, gate recipes, evolution, calibration,
parameter updates, gate ownership and persistence in workflow order. Keep basic
save/load separate from sharing/detaching. Extract detailed reuse constraints and
link them where necessary. Acceptance: each task has complete prerequisites,
supported inputs, observable output, explicit units/basis and visible mutation.
Preserve existing useful examples and checks rather than adding test scaffolding.

### Phase 3 — advanced learning and reference

Reconcile authoritative tutorial scripts with local generated edits, then revise
their narratives without changing physics or solver choices. Rework maps, Floquet,
tracking and labeling. Finish projection/reuse/tracking explanations, reference
grouping and development links. Audit historical/unlisted files. Acceptance:
unique advanced contracts remain reachable, reference coverage is strict, removed
APIs remain historical and every topic has a clear entry and exit.

### Phase 4 — rendered and execution verification

Review each changed diagram on the actual rendered site at 360/768/1280 CSS pixel
widths, both themes, normal zoom, and check 200% zoom for accessibility. Require
readable text, visible unambiguous arrows and no clipped/overflowing content.
Use the local guide's advisory node budget to improve failures, not as a pass
criterion. Check example outputs, API coverage and doctests through the existing
normal build when execution is authorized. Run full original-size tutorial
calibration/evolution only on an explicit request, and report it separately.
Acceptance: record pages/viewports/theme checks and actual execution mode/results;
do not pass stale preview output as newly validated numerical evidence.

## Build, preservation and link migration

`docs/make.jl` uses Documenter + Literate, then `npm ci` and VitePress, with strict
exported-docstring coverage. `docs/package.json` exposes `docs:dev` (watcher),
`docs:serve` (generated Markdown), `docs:build` and `docs:preview` (built site).
The active [contributing guide](../src/development/contributing.md) is the command
reference. Preserve the existing Mermaid plugin and `optimizeDeps` integration;
rebuilding content does not require replacing this pipeline.

Normal builds execute guide examples/doctests and cheap tutorial plots. Preview
uses `DOCS_EXECUTION=preview`, skips execution and can display stale cached full
results. Full tutorials use `DOCS_RUN_TUTORIALS=true`; refresh additionally uses
`DOCS_EXECUTION=refresh`. `DOCS_MARKDOWN_ONLY=true` skips npm/site work, not example
execution by itself. Caches live in `docs/.execution-cache`; generated Markdown
and site artifacts under `docs/build` are not authoring sources. Existing cache
and tutorial rendering checks are `docs/test/tutorial_cache.jl` and
`docs/test/tutorial_render.jl`. Do not run expensive workflows for this plan.

Before each move, inventory inbound Markdown links, Documenter `@ref` targets,
explicit anchors and VitePress navigation/home links. Retain stable page URLs
where feasible; use explicit old anchors or a brief compatibility page directing
readers to the new canonical location. Document the old → new anchor map in the
migration change. Update `docs/make.jl` and `.vitepress/config.mts` together. A
relocation passes only when both direct links and navigation resolve.

Preserve all pre-existing changes. In this audit the dirty generated
`docs/src/tutorials/tunable_coupler_control.md` must not be overwritten casually;
reconcile it with its Literate script before regeneration. The dirty build,
VitePress, guide and source files are also ongoing work, not a baseline to reset.
No numerical model, optimization, evolution or site build was executed to write
these working guides. Actual phase-0 validation is reported with the change.
