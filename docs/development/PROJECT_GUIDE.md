# QuantumDevices.jl project guide

Read this guide before changing this repository. It describes the current project
structure, physical contracts, and working practices. Use the separate
[code-style guide](code-style/README.md) for naming, layout, and readable Julia.
[AGENTS.md](../../AGENTS.md) governs assistant collaboration and planning.

For reader-focused pages, examples and embedded Mermaid diagrams, use the separate
[documentation-style guide](documentation-style/README.md). The
[documentation rebuild plan](DOCUMENTATION_REBUILD_PLAN.md) records the proposed
full-site migration; it does not describe an already completed rebuild.

Source and tests define current behavior. Recheck the affected implementation
when extending an API; this guide is an architectural map, not a frozen API list.
Legacy sources under `dev/` are historical references, not the active package.

## Structure and ownership

The package has one top-level module,
[`src/QuantumDevices.jl`](../../src/QuantumDevices.jl), with explicit `include`
and `export` statements. Feature entry files explicitly include their own files.
A new file is inactive until registered in the appropriate include sequence.
Respect dependency order; do not rely on filesystem discovery.

| Location | Owns |
| --- | --- |
| `src/symbolics/` | Scalar parameter identities, symbolic operator expressions, evaluation and rendering |
| `src/Components/` | Component declarations, operator generators, constructors and corrections |
| `src/interactions/` | Symbolic coupling declarations |
| `src/control_maps/` | Physical control conversion and map validation |
| `src/device/` | Mutable device registries, registration, operator access and parameter inventory |
| `src/recipes/` | Model definitions, scoped inputs, capture, parameter resolution and graph inspection |
| `src/model/` | Build preparation, construction, projection and numerical Hamiltonians |
| `src/gates/pulses/` | Envelopes, pulses, sequences, parameter paths and runtime pulse evaluation |
| `src/gates/recipes/` | Physical gate definitions, preparation, compilation and compatible model reuse |
| `src/gates/evolution/` | Solver-based propagation and gate matrix/phase extraction |
| `src/gates/calibration/` | Optimization problems, parameterization, metrics, results and working gates |
| `src/gates/repository.jl` | Device gate registration and artifacts |
| `src/utils/` | Shared operator tools, tracking, dressed-state labeling, Floquet and spectral analysis |
| `src/io/` | Pulse/device persistence, codecs, migrations and replay |
| `test/` | Feature tests, shared fixtures and explicit test runner |
| `docs/src/` | Documentation pages and API reference |
| `docs/examples/tutorials/` | Authoritative Literate tutorial scripts |
| `docs/development/` | Repository working guides, including this guide and code style |

Preserve the capital `C` in `src/Components/`; paths must work on case-sensitive
systems. Place domain code with its owning feature. Keep `overloads.jl` for
adapters and dispatch extensions beside the structures they serve. Follow nearby
`display.jl` organization where present; display methods must use the supplied
`io` and remain read-only. Avoid hiding numerical construction in display code.

For a new public feature, wire its definition into the feature entry file, export
it deliberately from the module when appropriate, and document its supported
entry points. Internal helpers do not need exports or a new abstraction layer.

## Main data flow

1. Component constructors declare parameters, symbolic Hamiltonians and operator
   generators. Interactions and device registration assemble the physical inputs.
2. `Recipe` captures a model construction definition, including selected inputs,
   retained states, interactions and overrides. It can combine or reduce upstream
   definitions without generating numerical matrices. [Ordered recipe
   steps](RECIPE_IMPLEMENTATION_PLAN.md) use `@model_recipe` to generate the same
   constructor calls.
3. `build(device, recipe; parameters=...)` resolves a captured definition and
   operating point, generates operators, assembles Hamiltonians and produces a
   `NumericalModel` with eigensystem and provenance.
4. Pulses and controls enter a `GateRecipe`. Gate preparation/build produces a
   `PreparedGate` with a fixed reference model, terms and resolved parameters.
5. `evolve(prepared; ...)` produces `GateEvolution`; matrix and phase helpers
   interpret that evolution in the requested state order and frame convention.
6. `CalibrationProblem` captures a starting gate, parameterization and reference
   projections. `solve` returns a `CalibrationResult` containing a candidate and
   native optimization solution. `QuantumGate` holds a working recipe and an
   optional independently captured calibration result.

Keep these boundaries visible in new code. Extend existing `build`, numerical,
`evolve`, parameter-path or backend interfaces rather than duplicating a second
pipeline in a convenience method or notebook.

## Physical and data contracts

### Declarations, parameters and ownership

Component constructors defer operator generation and diagonalization until build.
Validate declaration shape and local invariants at construction; perform numerical
work at the numerical boundary. A construction dimension is a state count, with
component-specific constraints such as the transmon's odd charge-basis dimension.
Keep construction dimensions distinct from retained eigenstate selections.
For a charge-basis transmon, diagonalize in the default 101 charge states
before retaining the lowest few energy eigenstates with `states`. Apply
the selection separately to each transmon before constructing tensor products.

Component-local aliases are string-keyed maps. Physical scalar identities are
atomic real `Symbolics.Num` variables with finite real inputs. Complex
coefficients can combine two real inputs. Native SymbolicQuantumTheory
expressions carry the operator owner and local name used by `OperatorRef`,
plus the consuming input and scope for bound references. Use the inspection
helpers in `src/symbolics/` for declarations and ordered factors.

Prefer symbolic approximation before numerical diagonalization and truncation.
Pass an SQT procedure directly to `Recipe(device, components, procedure)`
or `Recipe(upstream, procedure)`. It acts on the entire reference
Hamiltonian at its stage. Every built `ResolvedRecipe` owns its symbolic
Hamiltonian, physical operator assignments and complete products in its
construction basis. Keep the corresponding model properties as aliases.
When a later symbolic step follows numerical selection, retain the physical
operator identities and project complete products into that selected basis.
Consecutive symbolic steps share a basis and need only the last eigensystem
at a numerical boundary. Preserve a pure
reduction's inherited labels. Keep graph inspection, comparison, loading and
model reuse free of procedure execution. Use `derive` for fresh symbolic
inspection and `replay_derivation` for an explicit provenance check.

Recipe and model `.parameters` are read-only effective-value snapshots, with
atomic scalar identities as canonical keys and iteration. Exact full string or
Symbol names are accepted lookup aliases; short names are not inferred and
ambiguous names fail. Unresolved recipe values may be `missing`; explicit
definition assignments belong in an editable recipe's `.overrides`. Device
`.parameters` remains a multi-context value-and-location inventory. Do not
replace scalar identities with display strings or assume all parameter
dictionaries have Symbol keys. Follow the existing resolver
and parameter-path interfaces instead of inventing parsing rules.

Device registries are editable. Captured recipe storage and `ResolvedRecipe`
provenance preserve definitions and resolved values independently of later edits;
`draft(recipe)` provides an editable tree. Preserve scoped operator rebinding,
input ownership and interaction provenance when copying or composing recipes.
Frozen storage is not proof of compatibility with a different device: builds
still validate captured declarations against their device context.

Snapshot guarantees do not freeze arbitrary mutable state hidden in user
closures. Numerical arrays and QuantumObjects retain ordinary mutability; an
immutable outer struct does not make every contained value immutable. Do not
turn captured reference Hamiltonians or results into live views of working state.

### Bases, operator products and units

A leaf model keeps its construction coordinates. Diagonalization supplies
energy-ordered states and labels; it does not implicitly rotate every operator
into an eigenbasis. Explicit retained-state projection creates a new basis.
Hamiltonians, operators, products and states must agree on coordinates and
QuantumToolbox dimensions, not merely array sizes.

Evaluate a complete ordered operator word before projection at the owning stage.
In general `P' * A * B * P` differs from `(P' * A * P) * (P' * B * P)`.
Preserve the complete-product cache through staged reductions and composition.
A reused model must already contain the products required by added gate terms;
missing cached products require rebuilding with those terms, not multiplying
already truncated operators as a fallback.

Hamiltonians and energy parameters use frequency units `E/h`, in cycles per unit
time; GHz pairs with ns. Built-in gate evolution applies `2π` internally. For a
direct QuantumToolbox solver call, supply the conversion, for example through
`make_hamiltonian(...; scalar=2pi)`. Check the caller before adding a factor so
conversion occurs once. Document basis, units, normalization and state order at
new numerical boundaries.

### Gates and calibration

Keep the physical gate definition separate from calibration coordinates and
links, which belong to `CalibrationProblem`. Preserve automatic versus explicit
gate-duration policy when replacing pulses or updating parameter paths.

Propagation retains the full retained model space, including leakage and physical
relative phases. A selected computational measurement basis is not permission to
truncate evolution to that basis. Preserve reference state ordering, phase
conventions and explicit vacuum/energy-origin options when changing evolution or
metrics. Do not silently renormalize a projected gate matrix to hide leakage.

A solved candidate is not automatically a successful or validated calibration.
Preserve the native optimizer solution and status, and use explicit validation
for reevaluation. Editing a `QuantumGate` working recipe must not change its
captured calibration result; replaying the captured result has its own contract.
Persistence changes must preserve these distinctions and supported migrations.

## Practical change workflow

1. Inspect `git status` and the relevant diff before editing. Identify user work,
   especially notebook cells and generated outputs, and preserve unrelated edits.
2. Read the owning source, its callers and nearby tests. Trace input ownership,
   parameter resolution, basis changes and outputs across the affected boundary.
3. Choose the smallest change within the existing feature/API. For a full plan,
   first audit architecture and data flow, then specify target files and function
   signatures, purpose, inputs, outputs, callers, side effects, validation and
   tests. State scope, decisions and migration steps. Follow the review and
   delegation responsibilities in AGENTS.md.
4. Implement with the code-style guide and nearby conventions. Put validation at
   the boundary owning the invariant; keep forwarding overloads thin. Update
   public docstrings and affected guides when behavior or contracts change.
5. Run meaningful checks proportional to the change, review the complete diff,
   and report what changed, what was checked and any remaining limitations.
   Commit, publish or deploy only when requested.

For notebooks, keep cells focused on the physical workflow. Switching an existing
optimizer/backend or enabling multistart should usually take one or two extra
lines. Propose the smallest reusable helper/API before substantive library changes;
put sampling, validation, parallel execution and result plumbing in library code
when needed. Preserve physical setup, solver settings, flags, outputs, metadata and ongoing
edits. Do not restore removed sections. Do not run expensive builds, optimization
or evolution unless explicitly requested.

## Tests and documentation

[`test/README.md`](../../test/README.md) defines test modes and coverage.
Tests mirror features, and `test/runtests.jl` explicitly includes each active
file. Register new files there; reuse fixtures only where they clarify a shared
contract. Prefer physical invariants, limiting cases, projection/phase checks,
ownership checks and persistence round trips over assertions that mirror code.

From the repository root, run core coverage for ordinary changes that do not
affect optimizer backend integration:

```sh
julia --startup-file=no --threads=4 --project=. -e 'using Pkg; Pkg.test(test_args=["core"])'
```

Run the full suite for backend changes or full validation:

```sh
julia --startup-file=no --threads=4 --project=. -e 'using Pkg; Pkg.test()'
```

`Pkg.test()` activates test extras; directly including the runner is not equivalent.
Core retains all feature folders and native/default calibration coverage, omitting
only the broader optimizer backend integration file. CI runs the full suite with
four threads on Julia 1.11 and the current Julia 1 release. Use small focused
checks during development; document any checks you could not run.

Documentation setup and all execution modes are detailed in
[contributing and builds](../src/development/contributing.md). Keep the docs
environment separate from the root package environment. Edit tutorial scripts in
`docs/examples/tutorials/`; their `docs/src/tutorials/` pages are generated. Add
new site pages to `docs/make.jl` navigation and exported APIs to reference blocks.

```sh
julia --project=docs docs/make.jl
```

The normal build executes guide examples, small tutorial waveform examples and
doctests, audits exported docstrings, and builds the website with npm. Full
original-size tutorials require explicit `DOCS_RUN_TUTORIALS=true`; do not enable
that expensive execution without a request. `DOCS_EXECUTION=preview` skips examples
and doctests and may use stale cached results, so it is not production validation.
A documentation-only working-guide edit needs link/diff review, not a simulation
or site build. Finish with `git diff --check`; report actual checks performed.
