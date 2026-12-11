# Code-cell diagram update plan

Implementation is complete: **22 original Mermaid blocks across 15 authored
pages have been replaced or consolidated into 19 code-cell flows**. The accepted
flows in [pulses](../src/user_guide/pulses.md) and
[control maps](../src/user_guide/control_maps.md) remain unchanged, as do existing
executable examples. No package API, dependency, physical model, solver choice,
tutorial source or generated output was changed. Implementation and validation
acceptance are complete within the calibration-execution limit below. A minimal
workflow-guidance edit in `docs/src/development/contributing.md` accompanies the
15 migrated pages, shared CSS and this status record.

## Validation log

- All 70 current flow cells parsed; 67 executed across all 15 migrated pages in
  their documented setup and dependency order, with zero failures.
- The three expensive calibration continuation cells received syntax checks
  only; optimizer execution, candidate validation and adoption were not run.
- Source-contract review and `git diff --check` passed. Existing executable
  examples and accepted pulse/control-map flows were preserved.
- The final normal Documenter build passed examples, doctests, cross-references
  and the exported-docstring audit (`/tmp/qd-diagram-docs-build.log`). The final
  Vite production build passed in 6.21 s (`/tmp/qd-diagram-vite-build.log`).
- Automated browser checks passed all 90 cases: 15 pages × 360/768/1280 CSS px ×
  light/dark themes at normal zoom. Structural checks, source-copy/clipboard,
  font size, page overflow, internal code overflow and browser errors all had
  zero failures (`/tmp/qd_diagram_browser_results.json`). Representative
  screenshots received visual review; this is not a claim that every flow was
  manually reviewed in every viewport and theme.

## Audited architecture and authoring contract

Read against the [project guide](PROJECT_GUIDE.md),
[documentation style](documentation-style/README.md),
[rebuild plan](DOCUMENTATION_REBUILD_PLAN.md) and current source. The active
pipeline authors `docs/src/*.md`, processes Documenter examples/raw HTML through
`docs/make.jl`, and renders VitePress with its existing highlighting and copy
buttons. Current flows interleave `@raw html` section wrappers with ordinary
`julia` fences. Their code is selectable and copyable; no execution output belongs
inside the flow. Existing executable examples and their outputs remain outside.

The data boundaries to make visible are declaration → captured recipe → numerical
model/prepared gate → calculation → interpretation. Device registries are mutable;
`build` captures numerical context, `detach` returns a copy, and `save` writes a
bundle. Analysis and calibration calls can perform costly numerical work. A flow
must say which earlier cells to run, which branches are alternatives, and which
inputs are shared. A box must contain concrete Julia calls rather than a type
name, signature catalogue or an unexplained conceptual label.

Each standalone flow starts with imports and setup. A continuation names the
exact preceding example on the same page. A link to another page is a learning
prerequisite, not invisible runtime state. Keep one complete setup per page or
clearly scoped workflow; avoid duplicating lengthy complete examples solely to
fill boxes. Consolidate an abstract graph into its canonical procedure when that
produces a clearer page. State expected outputs and physical interpretation in
the caption/prose; do not add printed results or assertions to visual cells.

## Target files and layout

The migration covers the 15 authored pages inventoried below, shared rules in
`docs/src/.vitepress/theme/style.css`, a minimal workflow-guidance edit in
`docs/src/development/contributing.md`, and this status record. The accepted
pulse/map flows stay intact.
No navigation or new page is necessary. Do not edit `docs/build`, cached outputs,
generated tutorials, package source or tests for this migration.

Reuse `.qd-code-flow__cell` for cards and the existing scoped theme colors,
borders, headings and 14px code rule. Add a scoped `.qd-code-flow` wrapper and
small linear/fork/join layout modifiers only where multiple pages need them.
Keep page-specific grid areas scoped to their wrapper; do not globally alter
`pre`, `code`, Mermaid or VitePress copy buttons. Use native Julia fences, never
handwritten highlighted HTML or custom clipboard JavaScript. Linear flows stack;
forks can use two columns when both code cells fit. Joins must connect the
actual prerequisite branches, not merely adjacent cards. At mobile widths stack
in execution order and use headings such as “A. Inspect” and “B. Compile” so
meaning survives without decorative connectors. DOM order matches reading order.
Arrows are decorative (`aria-hidden="true"`); captions and numbered headings
carry the relationship. Wrap Julia arguments rather than shrinking below 14px.

## Complete inventory and implemented migration

Paths in this table are relative to `docs/src/`. Numbers identify the original
Mermaid blocks in source order, including those consolidated during implementation. Calls are
cell contents/continuations, not new function definitions. Expected output means
what the reader obtains, not an output block to put inside the diagram.

| Page / block | Setup provenance and concrete cells | Branches, output and effects |
| --- | --- | --- |
| `getting_started/quickstart.md` 1 | Continue the complete `first_rotation` setup. Group `prepared = build(device, gate_recipe)` → existing `result = evolve(prepared; saveat=range(0, 1; length=41), abstol=1e-9, reltol=1e-9)` → `M = gate_matrix(result; states=basis_states)`. Move/split those existing lines where useful rather than executing a duplicate solve. | Linear; ordered 2×2 amplitudes. Preserve explicit Pauli kets, zero idle frequency, tolerances, leakage and phase explanation. Build/evolution do numerical work. |
| `getting_started/workflow.md` 1 | Give this page a small explicit frequency-excursion setup adapted unchanged from `gate_recipes.md`: device/qubit at 1 GHz, `model_recipe`, `frequency`, GaussianZero pulse and `gate_recipe`. `model = build(device, model_recipe)` forks to `energies = model.spectrum` and `H = make_hamiltonian(model, gate_recipe)`. | Spectrum inspection versus compatible compilation; both consume the captured model. Compilation does not rebuild. Define the gate before its use; do not leave a `controls` placeholder. |
| `getting_started/workflow.md` 2 | Same setup; expose `pulse = Pulse(GaussianZero(0.3; duration=2.0); amplitude=0.1, offset=frequency)` → `control = Control(:frequency, frequency, pulse)` → `gate_recipe = GateRecipe(model_recipe; controls=[control])`. | Linear physical declaration. Full baseline is 1 GHz; no transverse term or X-rotation claim. Shared setup precedes these cells. |
| `getting_started/workflow.md` 3 | Continue that frequency gate: `prepared = build(device, gate_recipe)` → `result = evolve(prepared)`; fork to `M = gate_matrix(result; states=[(0,), (1,)])` and `U = unitary(result)`. | Matrix measurement versus full-input propagator; no selected-column evolution in this example. Frequency excursion changes phases. Preserve internal `2π` convention. |
| `getting_started/workflow.md` 4 | Consolidate into a short link/caption pointing to the complete calibration flow below. | Accounted removal: the frequency gate is not an amplitude-X calibration setup. Keep “Fit a control and check the candidate” heading and status/validation distinction. |
| `user_guide/components.md` 1 | Continue constructor example (`using QuantumDevices`, `q`, `r`, `t`, `ft`); select `q`: `device = QuantumDevice(:component_flow)` → `add_component!(device, q)` → `model_recipe = Recipe(device, [q])` → `model = build(device, model_recipe)` → `energies = model.spectrum`. | Two-state numerical model; registration mutates device, constructor/recipe do no diagonalization. Do not imply every declared component must join this model. |
| `user_guide/symbolics.md` 1 | Reorganize existing complete three-state example into expression (`variables`, `idle`, `EC`, `EJ`, `n`, `J`, `expression`) and numerical-input (`operators`, `defaults`) branches joining at `H = evaluate(expression, defaults, operators)`. | 3×3 Hamiltonian in supplied coordinates. Both maps are required; preserve ordered products and actual `OperatorRef` keys. No recipe/build is needed here. |
| `user_guide/recipes.md` 1 | Continue the existing `recipes` setup containing registered `q`, `r`, `coupling`: `model_recipe = Recipe(device, [q, r]; name=:idle, states=Dict(q=>0:1, r=>0:1), interactions=[coupling])` → `model = build(device, model_recipe)`. Keep `graph(device, model_recipe)` in its existing adjacent executable block outside the flow. | Four-state numerical build. Adjacent recipe-tree inspection produces display output and stays outside the no-output flow; direct `interactions` keyword is primary. |
| `user_guide/recipes.md` 2 | Continue that same example. `reduced = Recipe(model_recipe; states=0:2, name=:pair_three)`; add existing `q2` and physical `link`; join in the existing `larger_recipe = Recipe(device, [q, r, q2]; name=:two_qubits_and_resonator, inputs=(pair=reduced,), interactions=[link])` → `model = build(device, larger_recipe)`. | Three coupled pair states × two qubit states = six states. Distinguish inherited coupling from new link; no upstream `NumericalModel` argument. |
| `user_guide/gate_recipes.md` 1 | Repartition existing complete frequency-excursion example: pulse/control and `model_recipe` join at `GateRecipe(model_recipe; controls=[Control(:frequency, frequency, pulse)])` → `prepared = build(device, gate_recipe)` → `H = make_hamiltonian(prepared)`. | Controlled `QobjEvo`, endpoint reference at captured idle frequency. Keep endpoint checks/output outside flow. A no-control alternative would be static; no need to add it as a branch. |
| `user_guide/devices.md` 1 | Replace duplicate gate graph with a registry-focused flow using its existing complete setup: `q = add_component!(device, make_qubit(:q; frequency=1.0))` → `model_recipe = Recipe(device, [q]; name=:idle)` → `saved = add_recipe!(device, model_recipe)` → `registered = device.recipes[:idle]`. | Captured definition, no matrix construction or file IO. Link the existing “Register and detach gates” heading to canonical ownership procedure; do not duplicate detachment flow. |
| `user_guide/gate_ownership.md` 1 | Repartition existing complete `gate_ownership` example: `gate = QuantumGate(:idle_half, GateRecipe(model_recipe; duration=0.5))` → `add_gate!(device, (:idle, :half), gate)`; fork to `registered = get_gate(device, (:idle, :half))` and `independent = detach(device, gate)`. | Registration mutates device and supplied working model reference; retrieval returns same working gate, detachment independent embedded copy. Registry entry remains. Preserve moving-entry continuation. |
| `user_guide/calibration.md` 1 | Use complete `calibration_setup` example verbatim for device/zero-idle qubit, A, term, trial, prepared and target. `problem = CalibrationProblem(prepared, ["drive/amplitude"], target; states=[(0,), (1,)], lb=[.1], ub=[.4], evolution_settings=(;abstol=1e-9,reltol=1e-9))` → `result = solve(problem; maxiters=60)` → `checked = validate_calibration(result; save_evolution=true)` → `accepted = QuantumGate(:X, checked)`. | Explicit manual optimizer/validation continuation; inspect `result.solution.retcode` and `checked.validation.loss` before adoption. Validation returns new result, preserves native solution. Unsuccessful adoption can error; no automatic success claim. |
| `user_guide/persistence.md` 1 | Existing complete `persistence` setup with registered gate and `parent = mktempdir()`. Fork device branch `folder = save(device; path=parent)` → `restored = load_device(folder)` and standalone branch `independent = detach(device, gate)` → `gate_folder = save(independent; path=parent)` → `loaded_gate = load(gate_folder)`. | Separate roots, separate returned paths; do not join load calls as interchangeable. Filesystem writes and reconstructed objects; no build/evolution. Keep pulse save example outside or as a later short continuation. |
| `user_guide/floquet.md` 1 | Repartition existing `floquet_basis` setup: imports → actual `H = QobjEvo((0.17sigmaz(), (0.08sigmaz(), (p,t) -> cos(2pi*t))))` → `fb = get_floquet_basis(H, 1.0; evolution_settings=(;abstol=1e-10,reltol=1e-10))`. | Periodic drive, numerical propagation and quasienergies in principal frequency zone. Do not label a finite Gaussian pulse periodic. |
| `user_guide/floquet.md` 2 | Merge with block 3 into the fork after `fb`: `modes = propagate_floquet_modes(fb, H, 0.3)`. | Periodic micromotion branch; shared H and time are explicit inputs. No dynamical phase. |
| `user_guide/floquet.md` 3 | Other branch of same merged flow: `physical = propagate_floquet_states(fb, H, 0.3)`. | Includes quasienergy phase, not a second prerequisite for modes. Both may propagate numerically; basis does not store H. Existing costly resonance scan remains outside scope. |
| `user_guide/state_labeling.md` 1 | Add a tiny complete setup drawn from `recipes.md` (same registered q/r, dimensions, frequencies and coupling); bind `options = (; method=:global, nsteps=60, trajectory=identity, overlap_threshold=0.7)`. `recipe = Recipe(device, [q, r]; states=Dict(q=>0:1, r=>0:1), interactions=[coupling], dressing=true, dressing_options=options)` → `model = build(device, recipe)`; fork to `ket = model.states(1, 0)` and `diagnostic = model.eigensystem.tracking.diagnostics(1, 0)`. | Build owns the sampled interaction ramp; do not invent a public manual-ramp call. Label follows path, diagnostic is not probability of correctness. Name the two-component order explicitly; retain existing three-component illustrative text as a separate example. |
| `explanations/model_reuse.md` 1 | Use existing complete four-state flux example: `model = build(device, recipe; parameters=Dict(flux=>0.2))` and pulse/`gate = GateRecipe(recipe; controls=[Control(:flux, flux, pulse)])` join at `hamiltonian = make_hamiltonian(model, gate)`. | 4×4 captured-basis Hamiltonian without new build; relative control adds captured flux to the numeric waveform. Missing whole products or incompatible assignments require explicit rebuilding. |
| `explanations/projection.md` 1 | Repartition existing complete three-state custom-component/square example, preserving `dressing=false`. After `gate = build(device, GateRecipe(recipe; duration=1., terms=[Interaction(:square, recipe.inputs.c.operators.x^2)]))`, fork to `compiled = make_hamiltonian(gate)` and `naive = gate.model.operators[OperatorRef(:c,:x)]^2`; join at `different = !(compiled ≈ naive)`. | Expected true, interpreted in prose as complete-product projection versus multiplying projected factors. Mark naive branch as comparison, not recommended compilation. Keep coordinate explanation/equations; no internal projector helper becomes public API. |
| `explanations/state_tracking.md` 1 | Add a complete two-state fixed-basis history (representative below), `keys=(:left, :right)`, and auxiliary energies. `result = track_states(history; keys=(:left, :right), other=(energies=energy_history,), method=:global)`; fork to `result.indices(:left)`, `result.states(:left)` and `result.accuracy.minimum_overlaps(:left)`. | Public call owns assignment/phase alignment. Inputs unchanged; selected auxiliary data follows assignments. Candidate indices zero-based, samples one-based, overlaps squared. Do not expose internals as user steps. |
| `explanations/state_tracking.md` 2 | Reorganize existing complete `swap_coordinates = Qobj([0.0 1.0; 1.0 0.0])` and two-sample history example: histories/map join at `result = track_states(history; keys=(:physical0, :physical1), transports=[swap_coordinates])` → `result.indices(:physical0)`. | `[0, 1]` in reversed coordinates. Map converts previous into next coordinates; no inferred global embedding. Distinguish seed_transport and norm loss in adjacent prose, not a new branch. |

All 22 original blocks are accounted for: workflow 4; quickstart 1; components 1;
symbolics 1; recipes 2; gate recipes 1; devices 1; ownership 1; calibration 1;
persistence 1; Floquet 3; state labeling 1; reuse 1; projection 1; tracking 2.
The 19 implemented flows consolidate those original blocks; the workflow
calibration graph now points to the canonical calibration procedure.

## Representative code-cell content

These examples specify executable cell contents and dependencies, not new APIs.
The authored pages use the accepted HTML/fence pattern rather than Mermaid
labels. The validation log above records the implemented cells checked so far.

For Floquet, cell 1 owns all setup:

```julia
using QuantumDevices, QuantumToolbox
H = QobjEvo((0.17sigmaz(),
    (0.08sigmaz(), (p, t) -> cos(2pi*t))))
fb = get_floquet_basis(H, 1.0;
    evolution_settings=(; abstol=1e-10, reltol=1e-10))
```

Fork to cell A (micromotion) and cell B (physical solution); either can be copied
after cell 1 and neither depends on the other:

```julia
modes = propagate_floquet_modes(fb, H, 0.3)
```

```julia
physical = propagate_floquet_states(fb, H, 0.3)
```

For fixed-basis tracking, cell 1 creates normalized candidate samples with swapped
order and one changed phase, plus energies indexed in each candidate order:

```julia
using QuantumDevices
using QuantumToolbox: basis
history = [[basis(2, 0), basis(2, 1)],
    [-basis(2, 1), basis(2, 0)]]
energy_history = [[0.0, 1.0], [1.0, 0.0]]
```

Cell 2 follows identity through that ordering change:

```julia
result = track_states(history;
    keys=(:left, :right),
    other=(energies=energy_history,),
    method=:global)
```

Inspection branches can obtain `result.indices(:left)`,
`result.states(:left)` and `result.other.energies(:left)` independently. Expected
indices are `[0, 1]`, and left energy stays zero. This is a fixed coordinate basis,
so no transport is required. Use the separate swap-coordinate example for maps;
do not confuse candidate permutation with a change of physical coordinates.

## Source contracts and validation evidence

No functions are added or signatures changed. These existing boundaries constrain
the implemented cells; their current signatures were checked against source.

| Boundary / source | Inputs → outputs; callers, ownership and validation |
| --- | --- |
| `Recipe(device, components; states, interactions, dressing, dressing_options, ...)`, `Recipe(recipe; states, ...)` in `src/recipes/`; `build(device, recipe; parameters=..., dressed_threads=nothing, tracking_threads=missing)` in `src/model/construction.jl` | Captured definition → numerical model; component/recipe/labeling flows. Build resolves parameters, generates operators and labels. Recipe-tree inspection via `graph(device, recipe)` displays output and belongs outside flow cards. Read `test/model/{construction_basis,projection,reductions,validation}.jl` and recipe tests. |
| `GateRecipe(model_recipe; controls=Control[], terms=Interaction[], duration=nothing, metadata=(;))`; `build(device, gate; parameters=..., ...)` in `src/gates/recipes/` | Definitions → prepared capture; workflow/quickstart/gate cells. Added terms are outside reference diagonalization; no control-target duplication. Existing runtime/model_reuse tests cover the boundary. |
| `make_hamiltonian(model, gate; ...)`, `make_hamiltonian(prepared; scalar=1, ...)` in `src/gates/recipes/`; `evolve(prepared; states=nothing, saveat=nothing, ..., kwargs...)` in `src/gates/evolution/evolve.jl` | Compilation versus full retained-space solver work. `gate_matrix(result; states=nothing, output_states=nothing, step=...)` projects measurements without renormalizing leakage; `unitary(result; step=...)` needs full-input evolution. Source/tests in gates recipes/evolution are authoritative. |
| `CalibrationProblem(prepared, paths, target; states, lb, ub, evolution_settings, ...)`, `solve(problem; ...)`, `validate_calibration(result; evolution_settings, save_evolution, ...)` in `src/gates/calibration/` | Problem → candidate/native solution → new validation result. Calibration cells retain ordered references and explicitly costly continuation. Read calibration/results tests; constructor adoption can reject unsuccessful native status. |
| `add_gate!(device, path, gate)`, `get_gate(device, path)` in `src/gates/repository.jl`; `detach(device, gate)` in `src/gates/detach.jl` | Registration/retrieval/copy are distinct, tested in `test/device/gate_registration.jl`. `add_recipe!` captures definitions; it does not cache numerical builds. |
| `save(object; path=pwd(), overwrite=false, ...)`, `load(folder; ...)`, `load_device(folder; ...)` in `src/io/device/` | Filesystem bundle/reconstructed root; persistence flow. Keep existing default safety policy and overwrite settings. IO object/device/transaction tests provide evidence; no need to add a new test framework. |
| `track_states(state_history; seed=nothing, seed_transport=nothing, keys=nothing, other=(;), save_steps=:all, transports=nothing, method=:quick, degeneracy_atol=1e-9, degeneracy_rtol=1e-10, overlap_threshold=0.5, tracking_threads=1)` in `src/utils/tracking/track_states.jl` | Normalized kets → TrackingResult; tracking flows. N samples require N−1 QuantumObject maps previous→next. `seed_transport` separately maps seed→first. Inputs remain unchanged; loss is not renormalized. Multiple saved samples have key rows/sample columns; one saved sample gives vectors. Source validation rejects bad map shapes/counts; inspect tracking tests. |
| `get_floquet_basis(H, period; t0=0, params=nothing, evolution_settings=(;), unitarity_atol=1e-7, mode_atol=1e-7, degeneracy_atol=1e-9, degeneracy_rtol=1e-10)` in `src/utils/floquet/basis.jl` | Periodic frequency-unit Hamiltonian → FloquetBasis with folded energies, reference modes and diagnostics; performs propagation/Schur analysis. Nonunitary results are diagnosed, not silently repaired. |
| `propagate_floquet_modes(basis::FloquetBasis, H, t; params=nothing, evolution_settings=(;))`, `propagate_floquet_states(basis::FloquetBasis, H, t; kwargs...)` in `src/utils/floquet/propagation.jl` | Same H/parameters + absolute time → periodic modes or phase-bearing states. States multiply modes by `exp(-2πim*e*(t-t0))`; reference basis holds no H closure. Read Floquet tests before checking example outputs. |
| `projector_from_states(states)`, `selected_inputs(node, models)`, `leaf_products(operators, required, dimension)`, `projected_products(models, projectors, required)` in `src/model/projection.jl` (internal) | Build collects complete words, selects upstream eigenvector columns, multiplies full words before projection and tensors retained factors. These helpers are implementation evidence only, not diagram calls. Leaf construction coordinates remain; pure reduction orders retained eigenstates. Projection flow uses supported GateRecipe compilation and existing comparison. |

## Delivery order, anchors and acceptance

1. Review this architecture and cell inventory with the primary assistant before
   implementation. First migrate quickstart and the three concrete workflow
   flows; replace the workflow calibration graph with its canonical link.
2. Migrate components, symbolics, recipes and gate preparation. Reuse existing
   examples; change only setup prose necessary to make cell dependencies clear.
3. Differentiate device registry and gate ownership flows, then persistence and
   calibration. Keep optimizer/validation opt-in and filesystem effects explicit.
4. Migrate reuse, projection, labeling, tracking and the merged Floquet fork.
   Check the advanced API contracts above before editing their prose.
5. Finish shared CSS only as required by actual layouts, then review renderings.

Keep page URLs, headings and explicit Documenter anchors. In particular retain
workflow compatibility anchors, quickstart `Build-and-compose-recipes`, gate
recipe reuse/evolution anchors, and labeling/tracking transport/seed anchors.
Search inbound Markdown links and `@ref`s before moving any heading or replacing
its section. Record any unavoidable old → new anchor mapping in that migration;
add an explicit compatibility anchor/link rather than silently breaking it.
Consolidated diagrams do not require heading removal or navigation changes.

Validate code separately from appearance. First source-check every call and read
cells in dependency/branch order, ensuring each variable comes from an identified
setup and no branch reads its sibling's result. Diff-check unchanged physical
values, solver settings and existing executable outputs. When execution is
requested, validate tiny extracted cells in their stated order using the docs
environment and compare relevant invariants (dimensions, indices, phase/basis
meaning), not unstable printouts. Normal docs builds execute examples/doctests;
preview can contain stale cached outputs and cannot establish numerical validity.
Do not run model builds, evolution, calibration, resonance scans, full tutorials
or a site build merely to deliver this plan. Costly execution stays opt-in.

The rendered-review contract covers **every migrated flow** at 360, 768 and
1280 CSS pixels, light and dark themes, at normal zoom, following the current
documentation-style guide. A 200% zoom check is optional; if performed, record
its actual method and results. Verify code
is at least 14px, native copy buttons work and copy only code, argument wrapping
preserves syntax, no horizontal page overflow/clipping occurs, and fork/join
connectors remain unambiguous. Check narrow DOM reading order and prose fallback.
Log page, flow, width, theme and actual rendering/execution mode; do not claim an
unperformed check. Finish link review and `git diff --check`. No API question
currently blocks delivery. Completed automated checks and the scope of visual
review are recorded in the validation log above; costly calibration execution
remains outside this acceptance.
