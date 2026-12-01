# Documentation style for QuantumDevices.jl

Use this standard when authoring or rebuilding the site. Assume a physicist who
knows basic Julia but not package internals. Help that reader finish
a useful calculation and understand its result before presenting the API's full
range. The [project guide](../PROJECT_GUIDE.md) defines architecture and physical
contracts; the [code-style guide](../code-style/README.md) remains authoritative
for Julia formatting. The [rebuild plan](../DOCUMENTATION_REBUILD_PLAN.md) tracks
the proposed site migration; this guide does not claim that migration is done.

## Lessons from the reference sites

These observations were reviewed on 2026-12-01. They inform our local choices;
they do not imply that either project prescribes the rules below.

| Reference | Useful observed pattern |
| --- | --- |
| [QuantumToolbox brief example](https://qutip.org/QuantumToolbox.jl/stable/getting_started/brief_example) | A physical problem leads to named Hamiltonian parameters, a computation and its output. Alternatives follow the main path. |
| [QuantumToolbox QuantumObject guide](https://qutip.org/QuantumToolbox.jl/stable/users_guide/QuantumObject/QuantumObject) | Motivate the object's role in quantum calculations, construct it, then inspect its printed representation within a scoped topic. |
| [DifferentialEquations getting started](https://docs.sciml.ai/DiffEqDocs/stable/getting_started/) | Show a complete simple solve, then explain the problem, solve and inspection steps before increasing complexity. |
| [SciML documentation style](https://docs.sciml.ai/SciMLStyle/stable/#Documentation) | Put complete, opinionated common-use tutorials before reference; separate advanced performance topics, keep example variables stable, document shared interfaces and use concise summaries. |
| [SciML first simulation](https://docs.sciml.ai/Overview/stable/getting_started/first_simulation/) | Give the full code and plot, then break down the concepts step by step. |

## Write for a task and a reader

At the top of each page, state the physical question, the expected result and
prerequisites. Explain why the next object is needed before explaining its fields.
For example, a model recipe records a construction choice; a numerical model
provides the Hamiltonian and states needed for calculations. A list of types is
not an introduction to either role.

Give each page one primary job:

| Kind | Reader's question | Required shape |
| --- | --- | --- |
| Tutorial | How do I complete my first calculation? | Small complete example, visible result, explanation in execution order, next task |
| Task guide | How do I change or accomplish this? | Prerequisites, shortest supported procedure, interpreted result, relevant alternatives |
| Explanation | Why does the method or convention work this way? | Physical motivation, assumptions, equations/diagrams, implications and links to tasks |
| Reference | What is this API's contract? | Signature, meaning, inputs, outputs, units, mutation, restrictions and cross-references |

Keep task guides organized around actions: build a coupled model, shape a pulse,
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
Use tables to compare choices and lists for actual steps. Avoid opening with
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

## Embedded Mermaid diagrams

Write diagrams directly in fenced `mermaid` blocks, with `accTitle` and `accDescr`.
Each diagram answers one named question and has an adjacent prose explanation.
The text must remain understandable if the diagram cannot render. Do not replace
diagrams with screenshots of Mermaid or generated raster assets.

These are local design heuristics, not upstream recommendations or substitutes
for rendered review:

- Aim for 3–6 nodes; split diagrams above 8 nodes unless the rendered result is
  demonstrably clearer. Limit labels to roughly two short lines.
- Use short noun phrases for objects and verb phrases for transitions. Do not
  combine an object's definition, API signature and side effects in one box.
- Show one kind of relationship at a time: data flow, ownership or reuse.
  Separate unrelated subgraphs into independent figures.
- Put exact method calls and keyword arguments in nearby code, with shared names
  connecting that code to the diagram. Avoid escaped method syntax in nodes.
- Prefer a vertical flow for narrow screens. Avoid dense cross-links, long edge
  labels, decorative nodes and custom fixed font sizes that shrink the figure.
- Use theme-compatible colors and visible edges. Color never carries the sole
  meaning of a distinction.

A first workflow could show **Gate definition → Prepared gate → Evolution result**,
with edges labelled **build** and **evolve**. Explain device inputs
and the numerical reference model in the accompanying example, or a separate
figure if those relationships are the actual question. Do not imply a recipe
can be evolved directly or that a result changes when its source is edited.

Acceptance requires inspecting the actual rendered site at 360, 768 and 1280 CSS
pixel viewport widths, in light and dark themes, at normal browser zoom. Also
check 200% zoom for accessibility. As a local practical target, diagram labels
should render at least 14 CSS pixels high at normal desktop content width;
measure rendered text, not the unscaled SVG font declaration. A reader
must read every label without zooming, follow every edge without ambiguity, and
associate each object with nearby prose/code. There must be no clipped labels,
overlapping arrows or page-wide overflow; optional panning is no excuse for an
unreadable primary flow. If any of those fail, split or simplify the figure.
Record the pages and viewports checked. A node-count check alone cannot pass it.

## Reference and docstrings

Document the public interface next to its implementation. Give a concise purpose,
supported signature, physical meaning, units/basis, return type or structure,
mutation/ownership and important failure conditions. Show a tiny example when
the signature cannot convey the contract. Shared generic interfaces should have
one conceptual explanation with links to type-specific differences.

Render each documented export in its canonical reference block. Task guides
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
