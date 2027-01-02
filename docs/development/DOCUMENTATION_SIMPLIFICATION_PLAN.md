# Shorter guides for QuantumDevices.jl

**Editorial proposal after the recipe design review.** Make the first useful
result easy to find, run and interpret. Preserve both recipe interfaces and
the detailed physics behind them. Keep existing page URLs. This follows the
[previous rebuild](DOCUMENTATION_REBUILD_PLAN.md) and
[authoring guide](documentation-style/README.md).

## Pilot the change on one real calculation

Start [Recipes with Macros](../src/user_guide/recipes_with_macros.md) with
“How do I reduce three large components to an eight-state model?” Show one
factory, its call and the dimensions a reader can verify. Use the tested
constructor-backed form in the [hierarchy plan](RECIPE_REPRESENTATION_PLAN.md#build-a-hierarchy-in-one-recipe)
until the shorter syntax ships.

1. Register two transmons and a tunable coupler with two links. State the
   illustrative cutoff and units. Keep three, four and three levels locally.
2. Combine the registered links once. Inspect the 36-state stage with
   `graph(device, recipe)`. Build the eight-state result and check its shape.
3. Answer one follow-up question. To keep specific occupations, replace
   the final range with a list of tuples and keep dressing enabled. Explain
   the difference between rank and occupation in one sentence.
4. Link to the [direct constructor](../src/user_guide/recipes.md) for the
   same calculation, the [coupled tutorial](../src/tutorials/coupled_models.md)
   for a partial join and [projection](../src/explanations/projection.md)
   for the mathematics. Keep a single short SQT example on the macro page.

The constructor page owns selection syntax, input order and interaction
ownership. The macro page owns the sequence, what the generated function
accepts and when it runs. Give both pages one independently runnable setup.
Remove the second walkthrough of the same code within either page.
Only publish named operation calls, multiple ranges and baking after their own
package tests pass. Keep old working calls alongside any new syntax.

## Audit and proposed targets

At `42bfbc2`, [Documenter](../make.jl) lists 38 pages. Getting started
and Usage Guide account for 21 pages, 5,026 source lines, approximately
17,114 prose words and 1,098 nonblank Julia lines. They contain 57 code
flow cells and 200 raw HTML blocks. Source length includes formatting.
Judge improvement by the reader's path to a checked result as well.

| Evidence | First edit |
|---|---|
| The quickstart runs the X gate, then spends 81 source lines showing its steps again. | Keep the complete example and readout. Replace the replay with a two-sentence interpretation. |
| Recipes spans 622 lines. Mixing symbolic and numerical stages takes 239, and subsystem reduction takes 168. | Put the common reduction first. Keep one detailed comparison of approximation order in Symbolics and one hierarchy tutorial. |
| The first excursion in Gate recipes spans 175 lines. The voltage setup in Control maps spans 263. | Show one tested pulse and one checked Hamiltonian value per page. Move parameter variations below the result. |
| Persistence has about 1,884 prose words. The first standalone flow duplicates later examples. | Lead with a temporary-folder round trip. Move older formats and migration reports to the persistence reference. |

Proposed review goals for the 21 pages are **under 10,500 prose words**
and **under 800 Julia lines**. Aim for the first runnable example within
ten lines of the title, one checked result per primary task and at most
two suggested next calculations. Keep essential safety, units, basis and
convergence notes next to the relevant operation. Preserve standalone
examples when meeting a length target would make them incomplete.

Recount from the Markdown files in `PAGES` at each review. Outside fenced
blocks, remove inline link destinations and count whitespace tokens containing
a letter, digit or underscore, including headings and tables. Count nonblank
source lines in Julia, example, REPL and doctest fences. Record generated
tutorials and rendered API docstrings separately. Inspect total rendered
length and search results so moving duplicate text to another page does
not count as an improvement.

## Navigation and ownership

Use the existing [analysis chooser](../src/user_guide/analysis_tools.md)
as the pattern for the home page. Give each task one destination. Suggested
top navigation is Start, Models, Gates, Analysis and API, with tutorials,
saving, development and the version selector still directly accessible.
Use the same labels and order in `docs/make.jl` and
`docs/src/.vitepress/config.mts`. Keep the first visit focused on
“Build a model”, “Simulate a gate” and “Find an API”.

The following map covers all 38 entries. Paths are relative to `docs/src`
and omit the Markdown suffix. Group existing pages in the sidebar without
moving their files.

| Area | Pages and edits |
|---|---|
| Home and start | `index` offers the three paths. In `getting_started/`, `overview` keeps installation and one import check, `quickstart` keeps the X rotation, `workflow` becomes a short question-to-page table. |
| Models | In `user_guide/`, order `components`, `recipes`, `recipes_with_macros`, `models`, `parameters`, `symbolics`. Show one component choice table. Keep the recipe pilot above. Models interprets H, spectrum and labels. Parameters compares rebuilding with fixed-basis evaluation. Symbolics owns SQT bindings, approximations and the basis-order example. |
| Gates | `pulses` owns envelope timing, `gate_recipes` owns baseline and duration, `gates` owns propagation, leakage and phases. `control_maps` traces volts to absolute flux. `calibration` shows one fit and independent validation. Move exhaustive backend and path options to reference. |
| Devices and files | `devices` registers a definition once. `gate_ownership` contrasts sharing and detaching with one mutation check. `persistence` saves and reloads, with overwrite and executable-code risks visible before the relevant call. |
| Analysis | Keep `analysis_tools` as a short chooser. `floquet` checks periodicity, `tracking` follows one state through a sweep, `state_labeling` resolves a dressed occupation and checks ambiguity. |
| Explanations | In `explanations/`, `conventions` owns units and metrics, `projection` owns complete operator products, `model_reuse` owns compatibility, `state_tracking` owns transports and degeneracy. Keep equations and a decisive counterexample. Link to practical setup. |
| Tutorials | Keep `tutorials/coupled_models` as the worked nested model. Edit `docs/examples/tutorials/{transmon_resonator_control,tunable_coupler_control}.jl` for the two long tutorials. Add result summaries and navigation to major steps. Preserve physical values, run flags and costly calculations. |
| Lookup | `resources/api` maps verbs to functions. Keep all six `reference/` pages for `symbolics`, `models`, `gates`, `tracking`, `spectral_tools` and `persistence`. Index common keywords, move exact defaults into owning docstrings, preserve every exported entry. |
| Development | `development/extensions` keeps one minimal component extension and links to each interface. `development/contributing` puts common commands first and keeps cache, publication and recovery details below. |

## Implementation and review order

1. **Recipes first.** Check the pilot against the [macro](../../src/recipes/macro.jl)
   and [constructors](../../src/recipes/construction.jl). Compare local dimensions,
   final spectrum and tensor order from both entry points. Walk the path from
   home to the example and back to the API.
2. **Start and models.** Keep one executable block per example or a named
   continuation. Remove duplicate diagram code. Preserve a diagram only when
   it clarifies branching or ownership. Maintain the old heading anchors with
   explicit IDs or short links. Six links currently target
   `recipes.md#Mix-symbolic-and-numerical-steps`. Check those plus
   `Combine-two-branches`, `A-complete-X-rotation` and `Build-and-compose-recipes`.
3. **Gates and persistence.** Verify the distinct paths
   `build(device, recipe)` → NumericalModel and `build(device, gate)` →
   PreparedGate. Check GHz/ns, one 2π conversion, matrix order, leakage,
   explicit versus relative baselines, optimizer status and independent
   captured results. Retain one tested example per affected contract.
4. **Analysis, tutorials, reference and development.** Preserve tutorial
   sources and opt-in execution. Check API coverage and locate moved guidance
   by search. Preserve legacy pulse links and version fallback pages. Keep
   historical tomography pages out of current navigation.
5. **Release review.** Compare the before/after counts, incoming links and
   primary tasks. Ask a reader to find the three-component stack, change a
   flux bias, inspect a gate matrix and restore a saved gate. Record wrong
   turns and fix the first misleading heading. Check desktop and phone widths,
   both themes and code copy buttons. Verify the dev deployment and direct
   links after publication.

No package API, new dependency or build helper is needed. Keep
`generate_tutorials()` in [make.jl](../make.jl) responsible for generated
outputs. Use the existing [build instructions](../src/development/contributing.md).
Run normal Documenter examples, doctests, export checks and VitePress link
validation before release. Run `docs/test/tutorial_cache.jl` and
`docs/test/tutorial_render.jl` if tutorial generation changes. Preview
is for layout review. Full-size tutorial execution is opt-in.
