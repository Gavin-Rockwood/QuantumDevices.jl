# Documentation reference review

Reviewed 2026-12-01 through the GitHub connector against the official repository
sources below (`main` or `master` as linked). Branch links can change; this is a
dated, scoped observation record, not an exhaustive repository audit. The earlier
style guide drew on selected published pages. This follow-up adds source-level
build, navigation, tutorial and reference inspection. The
[unified documentation style](README.md) remains the authoring standard.

## QuantumToolbox.jl

Repository: [qutip/QuantumToolbox.jl](https://github.com/qutip/QuantumToolbox.jl).

| Reviewed source | Observation and local application |
| --- | --- |
| [`docs/make.jl`](https://github.com/qutip/QuantumToolbox.jl/blob/main/docs/make.jl) | Explicit navigation puts getting started before user guides and resources/API. DocumenterVitepress generates the site; doctest setup covers loaded modules, with a draft execution switch. Preserve our existing Documenter/Literate/VitePress pipeline and distinguish preview from execution checks. |
| [`docs/src/getting_started/brief_example.md`](https://github.com/qutip/QuantumToolbox.jl/blob/main/docs/src/getting_started/brief_example.md) | Harmonic-oscillator Hamiltonian, loss model, initial state and solver precede result access and GPU adaptation. Adopt physical setup → calculation → result; our first example instead uses the existing small closed qubit workflow. Its ordinary Julia fences do not establish that all upstream examples execute. |
| [`docs/src/users_guide/QuantumObject/QuantumObject.md`](https://github.com/qutip/QuantumToolbox.jl/blob/main/docs/src/users_guide/QuantumObject/QuantumObject.md) | Construction and displayed objects introduce type/dimension information; scoped examples then cover attributes, conversions and arithmetic, including incompatible products. Explain object roles and basis/dimension constraints before implementation detail. |
| [`docs/src/users_guide/time_evolution/sesolve.md`](https://github.com/qutip/QuantumToolbox.jl/blob/main/docs/src/users_guide/time_evolution/sesolve.md) | Physical equation leads to spin dynamics, returned solution, expectation values and plots. State-saving and expectation-saving distinctions are explained through output. Locally interpret selected-input evolution and gate projections explicitly; upstream solver conventions do not override our frequency units or internal `2π`. |
| [`docs/src/resources/api.md`](https://github.com/qutip/QuantumToolbox.jl/blob/main/docs/src/resources/api.md) | Explicit `@docs` blocks group objects, operations, generators, evolution and metrics. Retain our strict exported-docstring coverage and canonical topic reference blocks rather than duplicating full signatures in guides. |

## SciML

Repository: [SciML/DiffEqDocs.jl](https://github.com/SciML/DiffEqDocs.jl).

| Reviewed source | Observation and local application |
| --- | --- |
| [`docs/make.jl`](https://github.com/SciML/DiffEqDocs.jl/blob/master/docs/make.jl) and [`docs/pages.jl`](https://github.com/SciML/DiffEqDocs.jl/blob/master/docs/pages.jl) | Build copies some solver documentation from installed packages and composes navigation. Getting started and tutorials precede basics, problem types and solver references. Adopt the reader progression; do not import that ecosystem-sized hierarchy or copied-source machinery. Build currently disables doctests and relaxes selected warnings; those settings are not our validation policy. |
| [`docs/src/getting_started.md`](https://github.com/SciML/DiffEqDocs.jl/blob/master/docs/src/getting_started.md) | A scalar equation has a full solve/plot, then problem, solve and analysis explanations; systems and parameters follow. Output indexing versus interpolation is made explicit. Our first tutorial similarly needs an interpreted result and stable names before advanced features. |
| [`docs/src/tutorials/advanced_ode_example.md`](https://github.com/SciML/DiffEqDocs.jl/blob/master/docs/src/tutorials/advanced_ode_example.md) | Large stiff systems, Jacobian structure, linear solvers and GPU work are explicitly advanced; users are directed to try a simple solve first. Keep performance and costly calibration/evolution outside the first calculation. Reviewed as documentation structure, not executed or adopted numerical recommendations. |
| [`docs/src/basics/common_solver_opts.md`](https://github.com/SciML/DiffEqDocs.jl/blob/master/docs/src/basics/common_solver_opts.md) | Common options render the shared `solve` docstring rather than a parallel option list. Locally link task guidance to canonical interface documentation. |
| [`docs/src/tutorials/ode_example.md`](https://github.com/SciML/DiffEqDocs.jl/blob/master/docs/src/tutorials/ode_example.md) | This old tutorial path redirects to getting started. Preserve old page/anchor entry points when moving local content. |

[SciMLStyle's `README.md`, Documentation section](https://github.com/SciML/SciMLStyle/blob/main/README.md#documentation)
was read separately. It explicitly favors shared-interface documentation,
tutorials before reference, a complete common-use workflow, consistent variable
names, separate advanced material, concise docstrings and supported accessors
over fields. These support the unified guide; its physical conventions, first
qubit example, Mermaid budgets, viewport criteria and execution permissions are
local decisions. SciMLStyle formatting prescriptions do not replace our Julia
code-style guide.

## Limits and remaining validation

No upstream package source, test suite, complete documentation tree or wider
SciML ecosystem was audited. No upstream build or numerical example was run.
Repository branch sources and published stable documentation may differ.
The review establishes concrete authoring evidence, not local API correctness
or rendered-site acceptance. Local examples still need source/test checks,
appropriate execution and rendered review as recorded in the rebuild plan.
