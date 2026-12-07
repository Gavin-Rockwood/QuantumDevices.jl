# Documentation style for QuantumDevices.jl

Use this standard when authoring or rebuilding the site. Assume a physicist who
knows basic Julia but not package internals. Help that reader finish
a useful calculation and understand its result before presenting the API's full
range. The [project guide](../PROJECT_GUIDE.md) defines architecture and physical
contracts; the [code-style guide](../code-style/README.md) remains authoritative
for Julia formatting. The [rebuild plan](../DOCUMENTATION_REBUILD_PLAN.md) tracks
the site migration and validation status.

## Lessons from the reference sites

The initial guide used selected published pages. A scoped repository-source
review on 2026-12-01 subsequently checked build/navigation definitions, example
sources and reference organization. The [review record](reference-review.md)
lists exact paths, findings and limits. This is not a review of every file in
either repository or the SciML ecosystem. Observations inform our local choices;
only the SciMLStyle documentation section explicitly prescribes upstream style.

| Reference | Useful observed pattern |
| --- | --- |
| [QuantumToolbox brief example](https://qutip.org/QuantumToolbox.jl/stable/getting_started/brief_example) | A physical problem leads to named Hamiltonian parameters, a computation and its output. Alternatives follow the main path. |
| [QuantumToolbox QuantumObject guide](https://qutip.org/QuantumToolbox.jl/stable/users_guide/QuantumObject/QuantumObject) | Motivate the object's role in quantum calculations, construct it, then inspect its printed representation within a scoped topic. |
| [DifferentialEquations getting started](https://docs.sciml.ai/DiffEqDocs/stable/getting_started/) | Show a complete simple solve, then explain the problem, solve and inspection steps before increasing complexity. |
| [SciML documentation style](https://docs.sciml.ai/SciMLStyle/stable/#Documentation) | Put complete, opinionated common-use tutorials before reference; separate advanced performance topics, keep example variables stable, document shared interfaces and use concise summaries. |
| [QuantumToolbox build/navigation source](https://github.com/qutip/QuantumToolbox.jl/blob/main/docs/make.jl) | Getting started precedes topic guides and a separately grouped API; executable examples and docstrings share the Documenter pipeline. |
| [DiffEqDocs navigation source](https://github.com/SciML/DiffEqDocs.jl/blob/master/docs/pages.jl) | Getting started, tutorials, common interfaces and problem/solver references have distinct entry points. |

Apply those separations to this package's smaller workflow. Do not copy either
site's full hierarchy or dependencies. QuantumToolbox's brief example uses
ordinary Julia fences and introduces GPU execution immediately afterward; our
complete-example and opt-in execution rules below are deliberate local choices.
DiffEqDocs assembles some API pages from installed solver packages; our canonical
sources remain this repository's authored pages, Literate scripts and docstrings.

## Write for a task and a reader

Keep text brief and straight to the point. Use short paragraphs and focused
bullets; avoid walls of text. Favor simple diagrams for function relationships
and workflows. Give each figure a short caption and enough text to understand
the relationship when rendering is unavailable.

Break down relevant keyword arguments in compact bullets:

- `keyword=default`: meaning, units where applicable, and the effect of changing it.

Show only the keywords needed for the task; link to reference for the full list.

- Before an example first uses a nonobvious keyword such as `dressing`, briefly
  explain its purpose, behavior, default and why the example chooses that value.
  Naming an internal mechanism alone does not explain the choice.
- Show ordinary constructor capabilities directly, such as `interactions=[...]`
  in `Recipe`, before optional post-construction mutation. Examples and diagrams
  must not imply that a helper or mutation step is required when it is optional.
- Explain composition or reduction with a concrete before/after example: name
  the inputs and retained dimensions, distinguish inherited from added physics,
  and show where `build` produces a numerical model. A signature list or abstract
  diagram alone does not explain what the composition accomplishes.

At the top of each page, state the physical question, the expected result and
prerequisites. Explain why the next object is needed before explaining its fields.
For example, a model recipe records a construction choice; a numerical model
provides the Hamiltonian and states needed for calculations. A list of types is
not an introduction to either role.

Give each page one primary job:

| Kind | Reader's question | Required shape |
| --- | --- | --- |
| Tutorial | How do I complete my first calculation? | Small complete example, visible result, explanation in execution order, next task |
| Usage Guide | How do I change or accomplish this? | Prerequisites, shortest supported procedure, interpreted result, relevant alternatives |
| Explanation | Why does the method or convention work this way? | Physical motivation, assumptions, equations/diagrams, implications and links to tasks |
| Reference | What is this API's contract? | Signature, meaning, inputs, outputs, units, mutation, restrictions and cross-references |

Keep usage guides organized around actions: build a coupled model, shape a pulse,
evolve selected inputs, fit a control, save a gate. Move derivations and exhaustive
options to linked explanation/reference pages. Present a useful default path
before alternatives; place a caveat before code only when it prevents a likely
wrong result or destructive action.

The first tutorial uses a single two-level qubit and one controlled rotation.
It must reach an interpreted population or gate result. Coupled transmons,
hierarchical truncation, calibration and Floquet analysis follow later. Do not
promise a circuit abstraction or convenience API the package does not implement.

## A repeatable page structure

1. State the goal and what the reader should already know.
2. Show the smallest complete example and a meaningful output or figure.
3. Explain physical setup, object roles, computation and interpretation in order.
4. Show one useful change or verification when it serves the task.
5. Link to the next task and canonical contracts/reference.

Use headings the reader can predict, descriptive links and concise paragraphs.
Use tables to compare choices and bullets for steps or keyword arguments. Avoid opening with
ownership internals, a catalogue of keyword arguments or a site-wide diagram.
An output must answer the page's question: explain what the plotted lines,
matrix entries, fitted values or loss mean, including what they do not establish.
For example, population transfer alone does not establish a coherent gate.

## Executable examples and physical interpretation

Every standalone example includes imports, physical parameters and setup. Named
Documenter continuations explicitly say which preceding block they continue.
Plain Julia fences are either complete runnable code, an explicitly identified
continuation or clearly labelled illustrative/pseudocode. Never imply that
undefined `controls`, `terms`, `model` or `computational_states` already exist.

Use stable variable names within a workflow: `device`, `model_recipe`, `model`,
`gate_recipe`, `prepared`, `result`. Explain a necessary naming deviation.
Keep numerical settings at defaults unless changing them teaches a meaningful
choice or supports a stated error bound. Do not bury the domain workflow in
sampling, parallelism, optimizer adapters or validation scaffolding.

State relevant conventions next to first use, then link to canonical explanations:

- Hamiltonians use `E/h` in cycles per unit time; GHz pairs with ns. Built-in
  `evolve` applies `2π`; direct solver calls need exactly one conversion.
- Say which basis and state order a ket, operator or matrix uses. Construction
  dimension and retained-state count are different choices. A leaf's operators
  are not automatically rotated into its energy eigenbasis.
- State tensor-factor order and distinguish energy labels from Pauli basis indices.
- Explain drift, frame and normalization. No implicit rotating frame or RWA is
  promised. Projection preserves leakage and physical relative phases.
- Distinguish a declared recipe, a built/prepared capture, an evolution result,
  a fitted candidate and a validated calibration.

Use the [conventions](../../src/explanations/conventions.md) and
[projection](../../src/explanations/projection.md) pages as canonical definitions.
Keep short reminders in examples; do not maintain competing long definitions.
Separate working-state registration/detachment from save/load instructions.
Explain mutation where it happens: `add_gate!` changes registration and the
supplied working gate; `detach` returns a copy rather than removing an entry.
Captured objects do not freeze arbitrary mutable state inside user closures.

Examples should be small and deterministic. Put a meaningful invariant or
tolerance check next to expected output when appropriate. Avoid assertions on
unstable printed representations or exact optimizer trajectories. Label costly
calibrations, sweeps and original-size tutorials explicitly as opt-in. Never run
them merely to improve prose or diagrams.

## Diagrams

Show concrete object/function relationships and useful next actions. A diagram
should explain where inputs go and what the reader can do with the result.
Draw branches only for real alternatives; keep sequential construction steps in
execution order. Include required device context and verify calls against source.

For workflows readers should edit and run, put actual Julia code in each cell:

- Use plain `julia` fences with visible arguments and keyword values, preserving
  native copy buttons. Explain shared setup and execution order; each sequential
  cell may use variables introduced in earlier cells. Avoid placeholder calls.
- Validate code separately. These cells show code without automatic example
  outputs. Keep captions focused on purpose rather than narrating expected values.
- A small scoped HTML/CSS layout can group the cells and connect their flow.
  Label branches clearly without redundant instructions such as “Choose A or B”.
  Include cautions only where they prevent a likely mistake in this workflow.

Conceptual diagrams also use actual API object and function names: show which
objects a function accepts and produces, and where its result can be used.
Explain assembly, reuse or ownership through actionable relationships. For
example, a `Pulse` enters `Control`; controls and a `Recipe` enter `GateRecipe`.
Show only the connections needed for the question. The difference from a
runnable flow is the amount of code detail, not permission to use vague labels.

Use Mermaid for these relationships, with `accTitle`, `accDescr` and a brief
adjacent explanation that remains understandable without rendering. Keep labels
and supported calls short; put full signatures in nearby code. Show one
relationship at a time and split diagrams that mix unrelated questions.

Choose horizontal or vertical layouts according to the relationship. Keep
comfortable spacing and readable text; stack code cells on narrow screens
without implying that one alternative feeds another. Avoid cramped boxes,
font shrinking, dense cross-links and long edge labels. Colors must work in both
themes and cannot carry the sole meaning of a distinction.

Inspect changed diagrams at 360, 768 and 1280 CSS px in light and dark themes
at normal zoom. Keep labels and code at least 14 CSS px; check native copy
buttons, connectors, clipping (including internal SVG labels), and page overflow.
Split or reflow failures rather than shrinking text. Record the pages, widths
and themes checked. If testing zoom, record the actual method; device scale is
not browser zoom.

## Reference and docstrings

Document the public interface next to its implementation. Give a concise purpose,
supported signature, physical meaning, units/basis, return type or structure,
mutation/ownership and important failure conditions. Show a tiny example when
the signature cannot convey the contract. Shared generic interfaces should have
one conceptual explanation with links to type-specific differences.

Prefer supported accessors over enumerating implementation fields. Describe a
field as public only when its implementation/docstring establishes that contract;
printed object output alone does not establish a stable field API.

Render each documented export in its canonical reference block. Usage Guides
link to it rather than copying full keyword lists. Link internally using stable
anchors; preserve redirects or small migration stubs when relocating pages.
Keep a terminology table in the conceptual overview, and reuse those definitions
instead of introducing competing meanings for model, gate, prepared and result.

## Sources, generation and review

Edit authored pages in `docs/src/`. Tutorial scripts in `docs/examples/tutorials/`
are authoritative; `docs/src/tutorials/` pages are generated. Preserve existing
source changes, generated outputs, notebook metadata and caches. Reconcile local
generated-page edits deliberately with the script before regenerating; do not
erase them as build noise. Add navigation in `docs/make.jl` and keep VitePress
navigation/home links consistent in `docs/src/.vitepress/config.mts`.

Use the existing [build workflow](../../src/development/contributing.md), without
introducing a second documentation toolchain. Documenter, Literate and VitePress
already own examples, generated tutorials, API coverage and Mermaid rendering.
Preview skips execution and may show stale cached results; it is a visual editing
check, not numerical validation. Normal builds execute examples and doctests.
Full tutorial execution requires an explicit request and `DOCS_RUN_TUTORIALS=true`.

Before handing off a documentation change:

- Read it as the intended reader: can they state the goal, run the shown path,
  explain the result and find their next task?
- Verify signatures and physical/ownership claims against active source and tests.
- Check links, navigation, preserved anchors and rendered figures where changed.
- Run checks proportionate to the edit; a working-guide change needs link/diff
  review, not a site build or simulation. Finish with `git diff --check`.
- Report actual checks and remaining checks separately. Never describe planned
  rendering or numerical runs as completed validation.
