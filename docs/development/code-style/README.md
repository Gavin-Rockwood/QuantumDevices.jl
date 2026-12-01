# Code style for QuantumDevices.jl

Read this guide before writing or substantially editing Julia code here. It turns
recurring patterns in `dev/src_og`, `dev/src_v1`, and `dev/src_v2` into practical
defaults for Codex. They describe the code in those snapshots; they do not
establish who authored each line or make every legacy choice a rule.

Current architecture, public contracts, tests, task instructions, and nearby
code take precedence over historical examples. Preserve the local style when
making a narrow edit. Do not refactor working code just to match these defaults.

For current project structure, physical contracts, and change workflow, read the
[project guide](../PROJECT_GUIDE.md).

For documentation structure, examples and diagrams, use the adjacent
[documentation-style guide](../documentation-style/README.md). This guide remains
the authority for Julia formatting; the documentation standard complements it.

## The recognizable shape

- Write the physical workflow in order: identify inputs, construct operators,
  transform or evaluate them, assemble the result, and return it explicitly.
- Use descriptive intermediate names alongside familiar mathematical symbols.
  `initial_charge_operator`, `overlap_metric`, `H`, and `U` each have a place.
- Keep physical formulas compact and visible. Split conceptual stages rather
  than hiding the calculation behind generic orchestration.
- Give optional behavior named keywords. Keep convenience overloads thin and
  put reusable domain operations in small files near the types they serve.

## Evidence from the old sources

Paths are relative to the repository root. These local legacy directories may
be ignored or absent in a fresh clone; this guide includes small
examples so this guidance remains usable without them.

| Source | Observed pattern | What to carry forward |
| --- | --- | --- |
| [Original transmon](../../../dev/src_og/Circuits/Components/Transmon.jl) | Hamiltonian, eigensystem, projection, named operators, final result | Visible physical stages and meaningful intermediates |
| [Original circuit constructor](../../../dev/src_og/Circuits/CircuitConstructor.jl) | Dimensions, bare Hamiltonian, interactions, dressed states, result assembly | Keep domain stages in a readable order |
| [Original drive coefficients](../../../dev/src_og/Dynamics/Drives/DriveCoefficient.jl) | `get_drive` overloads extract inputs and forward keywords | Thin adapters around a shared implementation |
| [v1 transmon](../../../dev/src_v1/Components/transmon.jl) | `parameters` and `operators` named tuples, keyword tolerance, explicit return | Named domain collections and readable construction |
| [v2 transmon](../../../dev/src_v2/components/constructors/transmon.jl) | Positional implementation plus a forwarding keyword method | One implementation with thin convenience entry points |
| [v1 tracking](../../../dev/src_v1/Tracking/tracking.jl) | Allocation, explicit overlap loop, named result fields, strategy keyword | Transparent algorithms and replaceable existing strategies |
| [v2 quick tracker](../../../dev/src_v2/utils/tracking/trackers/quick.jl) | `indices`, `overlap_metric`, and `available` describe algorithm state | Direct loops when state changes matter |
| [Original sine envelope](../../../dev/src_og/Dynamics/Drives/Envelopes/Sine_Squared.jl) | Small scalar function with a visible formula and keyword controls | Keep simple mathematics simple |
| [v2 envelope overloads](../../../dev/src_v2/gates/pulses/envelopes/overloads.jl) | Dispatch by envelope type, small formulas, separate validation | Extend the existing domain interface |
| [v2 component overloads](../../../dev/src_v2/components/overloads.jl) | Thin `numerical` adapter and `Base.show(io, ...)` methods | Delegate instead of duplicating work; respect IO contracts |
| [Original module](../../../dev/src_og/QuantumDevices.jl), [v1 module](../../../dev/src_v1/QuantumDevices.jl), [v2 module](../../../dev/src_v2/QuantumDevices.jl) | Explicit includes and public API wiring; organization changes across versions | Follow today's module layout and export conventions |

Spacing, capitalization, annotations, containers, and documentation detail vary
between snapshots. The recommendations below resolve those variations for new
work; they are not claims of universal historical consistency. Do not copy stale
docstrings, duplicate snapshot files, broad untyped storage, obsolete APIs,
debug printing, or numerical defects as style requirements. Historical eager
diagonalization is not a requirement for current component constructors.

## Names, formulas, and layout

Use `snake_case` for functions, variables, fields, and keywords; use `PascalCase`
for types. Retain established API names. Use physical symbols or abbreviations
such as `EC`, `EJ`, `H`, `U`, and `ψ` when their meaning is clear in context.
Use descriptive names for bookkeeping, transformed quantities, and results.

Indent blocks by four spaces. Separate conceptual stages with a blank line.
Use spaces around assignments and keyword defaults. Keep formulas readable:
`4*EC*(ng - charge)^2` is consistent with the compact mathematics in the legacy
constructors; use additional spacing or intermediates when terms get complex.
There is no historical basis for a rigid line length or wholesale reformatting.
Wrap long signatures and argument lists across lines rather than compressing
several stages into one expression.

Prefer explicit `return` in multi-line functions. A one-line method is suitable
for a formula or forwarding adapter. Use short-circuit guards for simple
preconditions; use `if` blocks for branches with substantive work.

## Functions and data flow

Keep a function focused on a domain operation. Make inputs and outputs apparent
from the signature and final expression. Name intermediate quantities by their
role, as in the legacy construction sequence:

```julia
initial_charge_operator = num(dimension) - ncut
initial_hamiltonian = 4*EC*(ng - initial_charge_operator)^2
initial_eigensystem = eigenstates(initial_hamiltonian)
```

This excerpt illustrates naming and staging, not a complete transmon model or
the required implementation of today's constructors. Preserve current deferred
evaluation, basis bookkeeping, and other architectural contracts.

Put essential domain inputs in positional arguments and optional choices in
keywords, unless the current interface uses another convention. Forward options
through existing interfaces instead of repeating implementations. Prefer named
collections such as `(EC = EC, EJ = EJ)` and `(charge = charge, jump = jump)`
when they fit the current API; do not replace existing structures just for style.

Use dispatch for meaningful domain distinctions and adapters. Avoid introducing
a new framework, hierarchy, or dependency for a small variation. Keep explicit
overloads in `overloads.jl` beside the structures they extend, following the
current [source organization](../../src/development/contributing.md).

## Numerical code and types

Keep the equation visible and document units, basis, normalization, and indexing
where callers need them. Follow current frequency and solver conventions; old
examples do not authorize changing factors of `2π`, truncation, or tolerances.
Use existing numerical helpers rather than duplicating convergence checks or
stability fixes.

Use comprehensions for direct collections of values and explicit loops when
updates, ordering, or selection are part of the algorithm. Tracking code's
`indices`, `overlap_metric`, and `available` make such state easy to follow.
Do not vectorize a clear loop solely for appearance.

Annotate types to express a dispatch boundary, representation invariant, or
meaningful contract. Avoid decorating every local or restricting generic
numerical inputs without a reason. For new persistent data structures, choose
field types deliberately; legacy `Dict`, `Vector`, or untyped fields are not a
default performance strategy. Preserve supported precision, complex values,
and differentiation where the interface requires them.

Use `!` for mutating APIs according to Julia conventions, and make ownership and
mutation clear. Allocate with suitable element types when known. Do not add
allocations, caches, or in-place complexity without a domain or performance need.

## Validation, documentation, and checks

Validate at the boundary that owns the invariant. Use informative exceptions
such as `ArgumentError` or `DimensionMismatch`; avoid silent repair unless it is
part of the numerical contract. Reuse existing validation helpers and avoid
checking the same condition in every internal step.

Document public signatures, physical meaning, units, outputs, and non-obvious
limitations. Keep comments about reasons or numerical choices close to the code.
Do not reproduce the long field-by-field legacy docstrings when a short contract
is sufficient. Route display output through the supplied `io` in `Base.show`.

Check changed behavior with small, meaningful cases and relevant existing tests.
For numerical changes, check the affected invariant or limit, not just the
implementation's exact expression. A mechanical or documentation-only edit
does not require a new test harness or an expensive simulation.

## Notebooks

The following comes from [workspace instructions](../../../AGENTS.md), not a
survey of legacy notebooks. Keep cells focused on physical setup and the domain
workflow. An optimizer/backend change or multistart should usually add only one
or two lines through an existing interface.

Put reusable sampling, validation, parallel execution, and result plumbing in a
small library helper when needed. Propose the smallest helper/API before making
substantive library changes. Preserve unrelated cells, physical settings, solver
options, run flags, outputs, metadata, and ongoing edits. Do not restore removed
sections or run expensive builds, optimization, or evolution without a request.

## Small Julia templates

These illustrative examples show the shape of new code, not promised package
APIs. Adapt names, types, validation, return values, and file placement to the
current implementation. Do not introduce a new abstraction merely to use a
template.

### A visible physical calculation

```julia
"""
    charge_hamiltonian(EC, charge; ng = 0)

Return the charging contribution in the basis of `charge`.
`EC` is in frequency units; `ng` and `charge` are dimensionless.
"""
function charge_hamiltonian(EC, charge; ng = 0)
    shifted_charge = ng - charge
    hamiltonian = 4*EC*shifted_charge^2

    return hamiltonian
end
```

Assume an operator type supporting scalar shifts, as in the historical
constructors; a plain Julia matrix may require an explicit identity operator.
This helper only illustrates one term, not complete component construction.

### A thin convenience method

```julia
charge_hamiltonian(; EC, charge, ng = 0) =
    charge_hamiltonian(EC, charge; ng)
```

Keep computation and invariant checks in the canonical method. Add a keyword
entry point only when it serves real callers or follows the existing API.

### A small domain type with a scalar formula

```julia
struct GaussianProfile{T<:Real}
    sigma::T
    function GaussianProfile(sigma::T) where {T<:Real}
        isfinite(sigma) && sigma > 0 ||
            throw(ArgumentError("sigma must be finite and positive"))
        return new{T}(sigma)
    end
end

function profile_value(profile::GaussianProfile, t, duration)
    center = duration / 2
    return exp(-(t - center)^2 / (2profile.sigma^2))
end
```

Here `t`, `duration`, and `sigma` share time units. Pulse-window validation and
out-of-window behavior would belong to the owning interface. In real package
work, extend the existing envelope interface and reuse its checks instead of
adding this parallel type.

### A readable selection loop

```julia
function best_candidates(overlaps)
    nstates, ncandidates = size(overlaps)
    ncandidates > 0 || throw(ArgumentError("No candidate states supplied"))
    indices = Vector{Int}(undef, nstates)

    for i in 1:nstates
        indices[i] = argmax(view(overlaps, i, :))
    end

    return indices
end
```

This example assumes a conventional one-based matrix and independently chooses
each row's maximum. It is not a one-to-one tracker: production tracking must
preserve the existing assignment, tie, confidence, and indexing contracts.

## Before handing off a change

- Does the code read like the domain calculation, with units and basis clear?
- Does it use the existing API, ownership boundaries, and result conventions?
- Are new adapters small, and are new helpers justified by actual reuse or complexity?
- Are validation and tests proportional to the behavioral change?
- Did the edit preserve unrelated code, notebook cells, settings, and outputs?

For current source organization and checks, also consult
[development documentation](../../src/development/contributing.md).
