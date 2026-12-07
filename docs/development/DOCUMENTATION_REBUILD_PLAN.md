# Documentation rebuild plan

Status: active-page authoring for phases 1–3 is implemented in the current
change set. Normal execution and production build passed for the current
revision; rendered checks passed within the recorded scope below.
Audited 2026-12-01; no public APIs, dependencies or numerical behavior changed.

Completed page groups:

- **Phase 1:** first qubit rotation, coupled-model migration, landing/navigation
  and concise workflow diagrams.
- **Phase 2:** common model, component, symbolic, pulse, gate, calibration,
  parameter, ownership, reuse and persistence tasks.
- **Phase 3:** advanced maps, Floquet, tracking/labeling, shared explanations,
  tutorial narratives, API/reference grouping and development guidance.

The [scoped architecture and source audit](#existing-api-contracts-the-examples-must-demonstrate)
records the existing contracts used by this rebuild. Active source/tests remain
canonical; this is documentation authoring, not an API redesign.

Intentional limits:

- At the December 1 audit, full original-size tutorial evolution and calibration
  had not been executed. The December 7 transmon–resonator record below updates
  that scope; both complete tutorials have now been validated as recorded below.
- Historical/unlisted files and backups are preserved. `version-unavailable 2.md`
  is byte-identical to the active fallback and has no inbound links.
- The spectral backup describes obsolete APIs; surviving contracts remain in
  current docstrings. Historical cleanup is outside this change.
- At the December 1 audit, original tutorial numerical code was unchanged from
  HEAD; only its narrative was revised. That audit checked browser reflow at
  increased device scale, not true zoom.

Use brief explanations, small diagrams for relationships/workflows and bullets
for keyword arguments. The [documentation style guide](documentation-style/README.md)
provides the shared authoring contract.

## Transmon–resonator tutorial validation — 2026-12-07

- Reworked the tutorial into a step-by-step physical workflow while preserving
  physical parameters and solver settings. The earlier one-line `.overrides`
  correction aligns the example with the current API; no package API was added.
- Executed only `transmon_resonator_control` at full size with four Julia threads.
  Its five figures rendered, all three calibration results returned
  `ReturnCode.Success`, and validation losses were approximately 0.0012794,
  0.0003160 and 0.0002053. The Floquet resonance was 2.832307993 GHz with a
  −37.654354 MHz Stark shift. The tunable-coupler full workflow was not run.
- Final normal Documenter execution and VitePress production build passed.
  Browser checks passed at 360, 768 and 1280 CSS px in light and dark themes
  at normal zoom: all five images loaded, result and shift outputs and final
  gate adoption were present, and native copy buttons remained available.
  No page overflow, browser errors, preview banners or hidden-marker text was
  found. The resonance figure uses a square 720 × 720 layout (1440 × 1440
  raster pixels); its labels were reviewed in the generated figure.

## Tunable-coupler tutorial validation — 2026-12-07

- Reworked the coupler tutorial into the same step-by-step workflow while
  preserving its physical parameters and solver settings. Computational kets
  now use rendered mathematical notation.
- Full execution returned `ReturnCode.Success` with population validation loss
  0.0039090009. Both figures and the full four-input computational matrix were
  generated. The coherent SWAP loss was 0.5492461; leakage was approximately
  `[0.000000074, 0.0012411, 0.0013687, 0.1456281]` in computational input order.
  These diagnostics demonstrate why the population fit alone does not validate
  a coherent SWAP.
- Normal Documenter execution and the VitePress production build passed. The
  transmon–resonator full page was retained through a confirmed current-cache
  hit; both complete tutorial pages include their numerical outputs.
- Browser checks passed at 360, 768 and 1280 CSS px in light and dark themes
  at normal zoom: both images loaded, the success result, computational matrix
  and coherent diagnostics were present, six ket expressions rendered through
  MathJax, and 28 native copy buttons remained available. No raw ket prose,
  page overflow, browser errors, preview banners or hidden-marker text was found.

## Current diagram and navigation revision — 2026-12-02–03

The current revision replaces abstract object chains with source-checked inputs,
concrete calls and result/reuse branches. Workflow, pulse/control assembly, model
reuse, calibration and analysis diagrams show what the reader can do next.
The eight-section learning path below supersedes the earlier navigation grouping.
These edits preserve physical examples and do not introduce a circuit API.

The latest Recipes revision explains `dressing=true` versus `false` before use,
shows `interactions=[...]` in the constructor as the main path, and presents
post-construction mutation as optional. Its concrete coupled-subsystem example
reduces four states to three and combines them with a two-state component to
build six states. It explains aliases, tensor order, inherited versus added
couplings, and the boundary between recipe composition and numerical build.
Primary source review approved this revision.

Current revision validation:

- Normal Documenter rerun passed on the final source, including all five Recipes
  example blocks and the six-state size assertion, Devices and other examples,
  doctests, strict API coverage and cross-references.
- Final VitePress production build passed.
- Initial browser review found small diagram text and clipped multiline labels.
  Narrower single-column diagrams address width; scoped Mermaid SVG paragraph
  line-height/margin rules address clipping inherited from VitePress prose CSS.
- Final browser review passed 176 checks across 22 pages at 360, 768 and 1280
  CSS px in both themes, plus 640 CSS px with device scale 2 as a reflow
  approximation. The results recorded no rendering errors, browser errors,
  page overflow, broken images, SVG or foreignObject clipping, or diagram labels
  below 14 CSS px.
- Recipes, Components and Floquet screenshots were reviewed at 360 px in the
  light theme and 1280 px in the dark theme, alongside the earlier workflow,
  reuse and related figure reviews. Primary review also checked the final
  Recipes mobile screenshot and source.
- Validation is complete within this recorded scope. True browser 200% zoom was
  not performed; the 640 px/device-scale check is an approximation, not a claim
  of meeting that separate accessibility acceptance requirement.

The earlier validation record below applies to the preceding content only; it
does not certify this revision's diagrams, navigation or new pages.

## Earlier validation record

- Normal Documenter build passed in isolated `/tmp/qd-docs-review`: executed
  examples, doctests, strict exported-API coverage and cross-references.
- VitePress production build passed. Isolation preserved the user's live watcher.
- First-rotation and coordinate-transport examples also ran separately.
- Browser audit completed 152 checks across 19 pages, including all Mermaid
  pages and common tasks: 360, 768, 1280 and 640 CSS px, both themes.
- The 640 px checks used device scale 2 as a 200% reflow approximation;
  actual browser zoom was not tested.
- No page overflow, broken images or browser errors were found. Screenshots
  were reviewed for workflow, reuse, models, state tracking and pulses.
- The symbolics diagram was simplified after a small-label finding. All eight
  follow-up checks passed with 16 px labels and no overflow, broken images,
  clipping or browser errors; a 360 px light-theme screenshot confirmed legibility.
  VitePress production was rebuilt successfully after the fix.
- Local-link audit: 37 changed Markdown files and both navigation sources,
  zero potential issues. `git diff --check` passed.

## Scope and baseline audit

The active architecture has two build paths: a captured `Recipe` is built into a
`NumericalModel`; a `GateRecipe` adds controls and terms to a model definition and
is built into a `PreparedGate`, then `evolve` produces a `GateEvolution` for
interpretation. A numerical model need not preexist the gate definition.
Calibration is a separate branch that takes a physical gate, target and
parameterization and returns a candidate with optimizer status for validation.
Active source and tests, rather than historical examples, define each contract. Readers
need to learn why these boundaries help their calculation, not memorize types.

Before this rebuild, `docs/make.jl` navigation puts a flat, broad user guide before the
two advanced tutorials. Its “First model and gate” link opened a page titled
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

The baseline gates page supplies a useful small zero-idle qubit X rotation
and population interpretation. Reuse that verified source structure for the first
tutorial rather than inventing a circuit API. Keep coupled-model examples for the
next tutorial. Existing conventions and projection pages provide canonical
physical definitions; strengthen links instead of duplicating them everywhere.

## Target learning path and navigation

1. **Getting Started:** install, run one rotation, interpret its result.
2. **Tutorials:** coupled models and complete physical workflows.
3. **Usage Guide:** task-focused procedures for supported objects and functions.
4. **Recipes:** capturing and composing model definitions.
5. **Devices:** component registries and physical device assembly.
6. **Analysis Tools:** spectra, state tracking and Floquet calculations.
7. **Explanations:** physical conventions, projection and reuse contracts.
8. **API Reference:** canonical signatures, including development/build interfaces.

Keep existing useful URLs where possible. `user_guide/` may remain the physical
directory while navigation calls it “Usage Guide”; a directory rename has no
reader benefit by itself. Tutorials and guides state prerequisites and finish
with an interpreted result plus a next task. No page should require reading every
previous usage guide. The overview owns the short vocabulary: recipe (definition),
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

### Phase 2 — common usage guides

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
