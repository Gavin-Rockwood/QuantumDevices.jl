# SymbolicQuantumTheory backend migration plan

This plan replaces QuantumDevices' operator expression tree with native
SymbolicQuantumTheory (`SQT.QExpr`) while preserving numerical physics, parameter
resolution and captured recipe ownership. The full target is a recipe pipeline
that interleaves analytic component transformations and numerical construction,
including Schrieffer–Wolff (SW) expansions and transmon charge/phase to oscillator
representations with higher-order terms. It targets branch
`dev-add-SymbolicQuantumTheory`. This document proposes work; it does not announce
an implemented backend or a drop-in compatibility guarantee. The completed
[Step 1 audit and decision record](SYMBOLIC_QUANTUM_THEORY_STEP1.md) reports the
small probes and reviewed choices. Production migration is blocked by the
upstream complex runtime coefficient-adjoint contract.

## Scope and audit baseline

The audit uses QuantumDevices commit `9c470b25afa2f5b49013aba2f85baeee138de80d`
and SymbolicQuantumTheory commit
[`403134e6f8fb44eb2bad3eb4ff81280689b856e1`](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/tree/403134e6f8fb44eb2bad3eb4ff81280689b856e1).
The sibling checkout supplied source inspection and native contract probes.
The primary review verified the upstream revision. Small numerical baselines,
isolated dependency resolution and qualified imports have run; see the
[Step 1 evidence](SYMBOLIC_QUANTUM_THEORY_STEP1.md). Production implementation,
core/full package tests and expensive model/evolution scripts have not run.

In scope: the native expression foundation, analytic recipe stages, representation
changes, controlled SW expansions, numerical realization after analytic stages,
transformed drives/observables, capture, persistence and public migration guidance.
Out of scope: a second numerical backend, replacing QuantumToolbox or projection,
a persistence folder redesign, new notebook plumbing, unrestricted automatic
quantum calculus, or opportunistic refactoring.

### Audited boundaries

| Boundary | Current source and contract | Migration consequence |
| --- | --- | --- |
| Operator identity | [expressions.jl](../../src/symbolics/expressions.jl): `OperatorRef(owner,name)`, `BoundOperatorRef(scope,input,physical)` and tuple-backed `Sym` | Retain QD identities in owned declaration tables; native expressions reference declared SQT atoms. |
| Scalars | [parameters.jl](../../src/symbolics/parameters.jl), [evaluation.jl](../../src/symbolics/evaluation.jl), [parameter_values.jl](../../src/recipes/parameter_values.jl) | Keep atomic `Num` identities, aliases and effective `ParameterValues`; inspect complex conjugation separately. |
| Compilation | [terms.jl](../../src/symbolics/terms.jl) emits coefficient/ordered-word pairs | SQT's `terms` is not this interface; implement a narrow structural visitor. |
| Projection | [projection.jl](../../src/model/projection.jl) collects full products and evaluates before retention | Preserve ordered-word cache and stage ownership; never multiply projected factors as a fallback. |
| Capture | [snapshots.jl](../../src/recipes/snapshots.jl), [snapshot_storage.jl](../../src/recipes/snapshot_storage.jl), [inputs.jl](../../src/recipes/inputs.jl) | Reconstruct typed expressions when scope or ambient changes; freeze declaration state. |
| Recipe identity | [equivalence.jl](../../src/recipes/equivalence.jl) normalizes scope identities | Normalize scoped declaration keys and typed context structure, not runtime UUIDs. |
| Persistence | [symbolics.jl](../../src/io/device/symbolics.jl), [records.jl](../../src/io/device/records.jl), [recipes.jl](../../src/io/device/recipes.jl) | Add versioned native records and read-only legacy migration within existing layout. |

Upstream findings are pinned to the audited revision:

- [QExpr and constructors](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/tree/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/qexpression)
  provide native nonparametric expressions, scalar handling and TermInterface traversal.
- [Typed morphisms](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/structure/morphisms.jl)
  validate composition endpoints and context; substitution also requires matching typing.
- [Structural types](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/structure/types.jl)
  and operator declarations use UUID-bearing identity. Repeating a printed name is
  not a stable reconstruction mechanism.
- [Dependency pins](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/Project.toml)
  require Symbolics `7.46.0`, SymbolicUtils `4.51.0` and TermInterface `2.0.1`.
  The isolated Step 1 resolver preserved every existing package version and both
  qualified imports passed; see [dependency evidence](../../test/backend_migration/DEPENDENCIES.md).

## Architecture decisions

1. Store native `SQT.QExpr` in declarations and recipes. Remove the custom `Sym`
   AST after migration; do not maintain a persistent two-backend wrapper.
2. Keep `Num` for scalar parameters and QuantumToolbox for numerical operators.
   Keep QD owner and bound-input provenance independently of SQT display names.
3. Use minimal typed component and recipe ambient `MapObject`s. Recipe input
   operators are embedded into their consuming recipe ambient so local arithmetic
   works there. Reject a global/common formal ambient workaround.
4. Preserve complete ordered words through lowering and staged projection.
   Compiler lowering must not call SQT `simplify`, `expand`, or algebraic CCR
   rewrites. Finite truncated oscillators do not satisfy the infinite-space CCR.
5. At the numerical lowering boundary, accept only a validated generic
   atom/expression subset. Analytic stages may use explicitly supported SQT
   families/algebras under their captured assumptions. `QExpr` is not a
   blanket snapshot guarantee: atom data can contain arbitrary `Any`, and related
   spaces/algebras may contain mutable dictionaries. Freeze/copy declaration
   tables and validate reachable data at capture.
6. Use nonparametric expression nodes and vector/map declaration storage. Do not
   encode growing word or expression tuple lengths in type parameters; preserve
   the prior protection against compilation/type growth.

### Step 1 decisions and remaining blocker

The [decision record](SYMBOLIC_QUANTUM_THEORY_STEP1.md) supplies evidence and
compatibility details. All helper names below are **proposed QD APIs**, unless
explicitly identified as existing upstream APIs.

| Question | Required outcome before implementation proceeds |
| --- | --- |
| Cross-component arithmetic | Use explicit upstream `tensor` for disjoint maps in a shared `MapContext`; independently constructed components must first be rebound to the graph context, proposed at device registration or explicit device-owned lookup. Embed recipe inputs into a common recipe ambient for ordinary arithmetic. Migrate standalone `op(owner,name)` to component-owned lookup, without a global registry. Existing cross-component `a*b` is a deliberate source break. |
| Stable atoms and contexts | Use a QD-owned graph-local declaration table whose public constructors are called once per key; no upstream keyed constructor is required. Preserve aliases by lookup. Recipe identity alpha-normalizes incidental UUIDs/scopes while retaining physical owners and ordered supports; independent loads need not have native QExpr equality. Never use internal constructors or printed names as identity. |
| Scope reconstruction | Existing SQT substitution checks matching endpoints/context. Rebinding captured scopes needs a typed reconstruction visitor with a replacement declaration table, using public operations; blind substitution cannot change ambient. |
| Complex adjoint | Runtime probes confirm native real-Num adjoint loses required conjugation, and an explicit formal-conjugate workaround is not involutive. Require upstream supported formal/runtime coefficients preserving one atomic physical selector and complex runtime values. Production migration remains blocked; no global piracy or proxy split. |
| Constructor normalization | Accept canonical native-expression discovery for interaction variables, preserving explicit component parameter inventory. Reject unused explicit defaults and absent-target controls. Do not recover erased refs or substitute zero idle values before realization. |
| Dependency integration | The isolated resolver at the audited revision added SQT and the QD edge without changing existing versions; both imports pass on Julia 1.13.2. Production dependency pinning and the supported-Julia matrix remain future integration checks. |

No implicit unsafe type piracy, global ambient, or internal-constructor fallback
is an acceptable resolution. Resolve the upstream scalar blocker before phase 2.

## Target layout and contracts

Retain the existing feature boundaries. New files below are small adapters, not a
second compiler framework. Register new includes explicitly in feature entry files.

| Target file | Intended responsibility |
| --- | --- |
| `Project.toml`, `Manifest.toml`, `src/QuantumDevices.jl` | Dependency/import/export wiring after resolver validation. |
| `src/symbolics/declarations.jl` (new) | Owned operator/context table, stable graph keys and typed atom factories. |
| `src/symbolics/expressions.jl`, `overloads.jl` | Replace custom AST construction with native QExpr entry points; retire obsolete Sym arithmetic. |
| `src/symbolics/terms.jl` | Ordered lowering visitor; retain compiler-facing coefficient/word boundary. |
| `src/symbolics/evaluation.jl`, `parameters.jl` | Scalar evaluation and delayed conjugation contract; no second parameter system. |
| `src/symbolics/reconstruction.jl` (new), `rendering.jl`, `symbolics.jl` | Public-operation rebuild, display adaptation and explicit includes. |
| `src/Components/Component.jl`, `src/Components/constructors/`, `src/interactions/` | Native declarations and reviewed interaction construction syntax.  |
| `src/recipes/inputs.jl`, `snapshots.jl`, `snapshot_storage.jl`, `equivalence.jl` | Input embedding, capture validation, scope remapping and alpha-normalized keys. |
| `src/model/preparation.jl`, `BuildNode.jl`, `projection.jl` | Consume lowering output; preserve existing numerical/projection pipeline. |
| `src/recipes/AnalyticRecipe.jl` (new), `src/model/SymbolicModel.jl` (new), `src/model/analytic.jl` (new) | Captured mixed-stage Recipe node, symbolic result and supported analytic/build realization dispatch. |
| `src/gates/recipes/`, `src/gates/pulses/` | Adapt operator/scalar dispatch at existing control preparation boundaries only. |
| `src/io/device/qexpressions.jl` (new), `records.jl`, `symbolics.jl`, `recipes.jl` | Native allowlisted codec, graph tables and legacy Sym record reader. |
| `test/symbolics/`, `test/recipes/`, `test/model/`, `test/io/`, `test/gates/` | Extend owning feature tests; register any new files in `test/runtests.jl`. |

The following signatures are design proposals, not currently available methods.
`DeclarationTable`, `OperatorWord`, and `OrderedTerm` denote small internal data
structures; finalize names after the spikes, without making them public exports.

| Proposed signature | Inputs → output; callers | Side effects and validation |
| --- | --- | --- |
| `declare_operator!(table, ref::OperatorRef, ambient)::SQT.QExpr` | Physical identity and typed ambient → atom; component/interaction construction | Interns once in owned table; rejects conflicting declarations and unsupported mutable payloads. |
| `bind_operator!(table, ref::BoundOperatorRef, ambient)::SQT.QExpr` | Scoped identity → embedded atom; recipe inputs | Interns scoped declarations; checks input ownership and endpoint/context compatibility. |
| `operator_ref(atom::SQT.QExpr, table)::Union{OperatorRef,BoundOperatorRef}` | Declared atom → QD provenance; lowering and graph inspection | Read-only; rejects foreign/undeclared atoms and nonoperator quantum nodes. |
| `reconstruct_expression(expr::SQT.QExpr, source, target)::SQT.QExpr` | Expression plus source/target declaration tables → publicly rebuilt expression; capture, draft, IO migration | Mutates only explicit target interning table; checks endpoints, supported nodes and scope mapping. |
| `ordered_terms(expr::SQT.QExpr, table)::Vector{OrderedTerm}` | Native expression → scalar coefficient and ordered reference word; build/gate preparation | Read-only bounded structural traversal; rejects unsupported operations before numerical work. |
| `validate_expression(expr::SQT.QExpr, table)::Nothing` | Expression → validation success; declaration/capture/load boundaries | Read-only; checks typed subset, declaration reachability and immutable snapshot eligibility. |
| `expression_key(expr::SQT.QExpr, table, scopes)` | Expression and alpha-renaming map → stable structural key; recipe hashing | Read-only; excludes incidental UUID/display identity; preserves physical owner/input distinctions and factor order. |
| `encode_qexpr(expr::SQT.QExpr, writer, path)` | Expression and graph writer → versioned record; existing IO dispatch | Registers stable graph-local declaration IDs, with conflict checks and path errors. |
| `decode_qexpr(record, reader, path)::SQT.QExpr` | Allowlisted record and graph reader → validated expression; load | Interns declarations in reader table; public reconstruction only, rejects unknown tags/IDs/versions. |

At the numerical boundary, `ordered_terms` accepts scalar constants/Num coefficients, declared atoms,
addition, scalar scale, ordered multiplication, tensor, adjoint and nonnegative
integer powers. Scalar-only supported functions remain in the existing scalar
codec/evaluator. Quantum `exp`, `sin`, `cos`, arbitrary SymbolicUtils objects,
states, traces and other quantum calculus nodes fail with actionable errors.
Tensor lowering follows declared factor order and ownership, preserving order
within each owner in the physical word; it does not sort words or commute factors. Adjoint reverses words and conjugates coefficients
under the resolved complex-scalar contract. Zero and identity retain their typed
ambient until lowering establishes the numerical identity dimensions. A typed map
identity lowers to an empty word while its ambient supplies support/dimensions;
scalar-only Hamiltonians require explicit component/recipe ambient context.

## Mixed analytic and numerical recipe target

The foundation above is the first milestone, not the final feature scope. Add
explicit analytic stages to the existing captured recipe graph. Proposed
`AnalyticRecipe <: Recipe` holds a source `Recipe` and a captured vector of steps;
existing Leaf/Composite construction remains the source graph. Symbolic inspection
of a component must not require constructing matrices or choosing a numerical
construction dimension. Proposed
`build_symbolic(device, recipe; parameters=Dict())::SymbolicModel` resolves that
graph and applies supported analytic stages. Existing `build(device,
analytic_recipe; parameters=...)` realizes the final symbolic model through QD
numerical construction. These are proposed integration points, not current APIs. A numerical stage
consumes a validated analytic result through QD lowering and operator generators;
an analytic stage consumes a symbolic model, never an unlabelled truncated matrix.
Analytic algebra may use SQT normalization under declared assumptions. Compiler
lowering remains a separate ordered operation and never invokes those rewrites.

The following stage types and signatures are **proposed QD design**, not existing
runnable APIs. Before implementation, audit recipe dispatch and agree the smallest
extension that represents these contracts without introducing a parallel pipeline.

| Proposed contract | Inputs and outputs | Required validation/provenance |
| --- | --- | --- |
| `SymbolicModel` | Native Hamiltonian, named drive/observable expressions, ambient/declaration table, assumptions and transformation history | Frozen capture; explicit units, tensor order, operator roles and source recipe identity. |
| `RepresentationStep` | Model plus declared source/target representation and operator map → model on target ambient | Distinguish exact algebraic rewrite, unitary basis change, local chart approximation and finite numerical projection; validate map coverage and state interpretation. |
| `NumericalLiftStep` | Source numerical recipe/model, frozen parameter snapshot, basis/state order, dimensions, retained-state selections and matrix-unit declaration map → parameter-frozen `SymbolicModel` | Explicit build/diagonalization boundary; preserve projection history and identity, with no recovery of free symbolic dependence. |
| `apply_numerical_lift(device, source, step::NumericalLiftStep)::SymbolicModel` | Source plus explicit lift settings → frozen symbolic matrix-unit model; mixed recipe preparation | May perform requested numerical build only at this explicit stage; validates operating point, coordinates and state selections. |
| `SeriesStep` | Model plus expansion parameter, center, retained order and remainder policy → ordered polynomial model | Record Taylor/order convention and assumptions; reject uncontrolled discarded terms and unsupported nonanalytic coefficients. |
| `SWStep` | Model plus perturbation parameter/order, block decomposition and solver policy → effective model plus generator, residual and denominator conditions | Transform drives and observables with the same generator/order; preserve full transformed Hamiltonian separately from selected effective block. |
| `apply_analytic_step(model::SymbolicModel, step, context)::SymbolicModel` | Captured step and symbolic input → immutable result; recipe preparation | No device mutation or numerical diagonalization; validates assumptions, stage endpoints and supported representation. |
| `realize_symbolic(model::SymbolicModel, construction, parameters)` | Symbolic model plus existing QD construction choices → inputs to normal numerical build | Validate denominator/domain conditions at the operating point, generator coverage, truncation and basis; evaluate full words before projection. |

`build_symbolic` must not implicitly diagonalize. If an existing source Recipe
contains numerical retained-state selections, require an explicit
`NumericalLiftStep` or reject it; never discard those selections or describe their
numerical projection as an exact formal symbolic operation.

An explicit numerical-to-symbolic stage may lift a frozen numerical operating-point
model into matrix-unit operators. It records basis, dimensions, parameter values
and truncation history; it cannot recover free symbolic parameter dependence or
undo prior projection. Its output is parameter-frozen, and changed values require
rebuilding the numerical source and lift.

Late gate-added terms must traverse the stored transformation chain with the same
assumptions/order, or preparation must reject and require a rebuild. Transforming
only the drives known at initial model construction is insufficient. A fixed operating-point transformation may validly compile free-parameter dynamics
in that fixed basis, preserving current `make_hamiltonian` behavior. Reevaluation
is required when the user requests an updated instantaneous transformation as
parameters change; time dependence then also requires its connection term.
Validate the chosen fixed or updated approximation and denominator conditions.

A stage records all input expression/declaration keys, assumptions, transformation
settings, expansion center/order, parameter dependencies and upstream version.
These enter recipe identity and cache keys. Changes to operating-point parameters
invalidate numerical realizations; changes to assumptions, expansion order,
representation, generator, source definitions or transformed controls invalidate
analytic artifacts too. Never reuse a transformed Hamiltonian with original drives
or observables silently. Capture/load must preserve the whole transformation chain.

An exact basis change records its invertible/unitary map and transforms states,
Hamiltonian, drives and observables consistently. An approximation records its
validity domain and omitted terms; an SW block selection is not a retained-space
numerical projector. Time-dependent changes require their connection term and
explicit frequency-unit convention, including conversion of SQT `hbar` conventions
to QD `E/h`. For frequency Hamiltonians and time in ns, the transformed
Hamiltonian connection is `im/(2π) * (∂t U) * U†`; use `hbar=1/(2π)` in matching
SQT frame conventions, or consistently convert the whole calculation. Unsupported
dynamic cases must fail rather than omit that term.

Component analytic sources and finite numerical generators remain distinct.
Transmon analytic cosine/shift vocabulary needs a declared representation and
realization map. Adopting SQT does not require approximating the existing numerical
cosine: retain analytic quantum cosine where supported and realize a recognized
term through the existing `:jump / 2` charge-basis operator or an explicitly validated
representation. Unmapped generic quantum functions still reject at lowering.

For the transmon workflow, keep the compact charge/phase model distinct from a
local oscillator expansion. Record periodic boundary/domain assumptions, offset
charge handling, expansion point, oscillator normalization and powers retained
from the Josephson cosine. A charge/phase-to-oscillator approximation is not a
claim of globally exact finite-dimensional unitary equivalence. Compare its
low-energy spectrum and transformed charge/flux drive matrix elements against the
original charge-basis construction over a declared validity range.

The audited upstream [SW implementation](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/perturbation/schrieffer_wolff.jl)
returns generator, transformed/effective Hamiltonians, residual and denominator
conditions; it performs no state-space reduction. `transform(A,result)` applies
the same conjugation to an operator, not a state transform or projection. Its
[HarmonicSolver](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/perturbation/solvers/harmonic.jl)
provides a particular finite-harmonic solution with time-independent H0; arbitrary
Gaussian drives or flux ramps require a supported custom solver. The
[oscillator bridge](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/representations/sections/oscillator_bridge.jl)
is a declared Cartesian polynomial mapping, not a transmon conversion API.
Applicability to QD's minimal typed declarations needs an adapter spike: expose
explicit supported analytic families/algebras without pretending generic map atoms
already supply the required commutator relations. Demonstrate SW block/generator
requirements and representation domains before phase 6.

The audited [basis rewrite](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/operations/basis_rewriting.jl)
changes ladder/quadrature vocabulary and may leave unsupported generators
unchanged, so stage validation must check complete map coverage. Public
[`AlgebraHomomorphism`](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/structure/homomorphisms.jl)
checks generator images against declared relations; use its supported strategy
and representation action where applicable. The oscillator bridge requires
explicit mass/frequency/hbar/units, covers one Cartesian coordinate and ordered
polynomials, and does not map states or quantum `cos`/`sin`/`exp`.

SW uses a real bookkeeping parameter distinct from physical parameters; replacing
it by one is an explicit final operation after retaining order/remainder metadata.
Upstream power series expands one parameter per call; multivariate order policies
must be explicitly designed rather than inferred. Time-dependent stages follow
[frame conventions](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/403134e6f8fb44eb2bad3eb4ff81280689b856e1/src/calculus/frames.jl).

## Public compatibility and persistence

| Surface | Intended compatibility |
| --- | --- |
| `ParameterValues`, `Num` parameter keys, aliases and overrides | Preserve semantics and atomic identities. |
| Component constructors and physical defaults | Preserve setup, generator dimensions, units and deferred construction. |
| Operator values / custom `Sym` introspection | Deliberate representation change to QExpr; document removed `.expr` assumptions and affected extension methods. |
| Same-ambient recipe-input arithmetic | Preserve physical meaning through typed input embedding; validate with captured/reused recipes. |
| Products of disjoint component operators | Migrate to explicit tensor composition after rebinding into a shared graph context; ordinary multiplication remains for embedded same-ambient recipe inputs. |
| `build`, projection and QuantumToolbox numerical results | Preserve basis, tensor-factor order, dimensions, eigensystem and complete-product requirements. |
| Controls and gate evolution | Preserve coefficient phases, runtime complex values, leakage and exactly-once `2π` conversion. |
| Existing saved Sym records | Read migration to native declarations/expressions; new saves use native records only. |
| Foreign/general SQT expressions | Supported subset only; reject unsupported atoms/functions at owning boundaries. |

Use a new versioned `qexpr` record with an allowlisted node vocabulary, explicit
scalar records and graph-local declaration/context IDs. Preserve repeated atom
identity within a loaded graph and the provenance needed for recipe hashes.
Do not serialize process UUIDs as the sole semantic identity. Decode scalar
records through the existing scalar codec; never execute arbitrary `eval`.
Legacy `sym` records are read into the new declaration table and reconstructed;
no dual-format writer or persistence folder redesign is planned. Test shared
references, nested scopes and incompatible/corrupt records before switching saves.

## Phases and acceptance gates

1. **Freeze baseline and settle spikes.** Inventory public Sym uses and all
   constructors/callers; record small baseline fixtures. Resolve typed interaction
   syntax, stable reconstruction, complex adjoint and dependency compatibility.
   Gate: written API choices with source-backed/runtime evidence, before live migration.
2. **Introduce declarations and lowering.** Add native table/visitor helpers and
   focused contract tests while migration work is isolated. Compare ordered terms
   against current fixtures without invoking algebraic simplification.
   Gate: supported subset, rejection behavior, finite oscillator products and
   phase-sensitive coefficients agree. Any temporary comparison harness is test-only.
3. **Migrate construction and capture.** Switch component, interaction, recipe and
   gate declarations to QExpr; preserve BoundOperatorRef ownership in tables.
   Gate: nested input scopes, copied captures, draft/rebind and alpha-normalized
   recipe hashes pass, including independently constructed equivalent recipes.
4. **Migrate IO and remove custom AST.** Add native records and legacy reads; remove
   persistent Sym fields and obsolete overloads after consumers switch.
   Gate: save/load identity and numerical round trips, legacy fixture migrations,
   safe rejection and graph-sharing checks pass.
5. **Validate the native foundation checkpoint.** Run focused checks, core and full package
   tests in supported Julia environments; review compile/runtime measurements.
   Update operator examples and extension contracts for the foundation.
   Gate: foundation physics/ownership checks pass; this is not the full feature release.

6. **Add analytic graph stages.** Finalize captured model/step contracts and
   source-to-target declaration maps; implement exact representation steps first,
   then controlled series and SW stages with transformed controls/observables.
   Gate: analytic stage hashes, capture and IO preserve assumptions/history;
   incompatible domains and unsupported maps reject before numerical construction.
7. **Deliver transmon analytic/numerical workflow.** Compose charge/phase source,
   oscillator approximation, optional SW elimination and QD numerical realization.
   Gate: order convergence, denominator validity, transformed-drive physics and
   comparison to the original numerical model are documented and tested.

8. **Validate and document the complete mixed pipeline.** Run supported Julia
   core/full suites, analytic/numerical integration fixtures and performance checks;
   document the transmon workflow, stage contracts and intentional source breaks.
   Gate: both the native foundation and analytic recipe acceptance matrices pass.

Each phase should leave reviewable commits. Do not merge partial native storage
that silently drops provenance or falls back to multiplication after truncation.

## Validation matrix

Use small deterministic fixtures and existing feature tests. No large notebook,
optimization or evolution execution is required to review this plan.

| Area | Required evidence |
| --- | --- |
| Baseline declarations | Qubit, resonator, transmon and flux-tunable transmon Hamiltonians/parameters; unchanged construction dimensions and generator ownership. |
| Ordered physics | Noncommuting words, adjoint reversal, powers 0/1/2, scalar identity, tensor factor order; direct construction-space matrices match. |
| Projection | A truncated oscillator word where `P'ABP != (P'AP)(P'BP)`; nested reductions and reused-model missing-product errors preserve the full-word cache. |
| Typed composition | Disjoint maps reject invalid `*`; supported tensor/embed workflow matches physical interactions; wrong contexts/endpoints reject early. |
| Cancellation and discovery | `H-H`, `0*ν*A`, scalar-only identities, unused defaults and controls; verify explicit declaration metadata versus canonical-expression discovery under the chosen contract. |
| Scalars and controls | `Num` atomic keys/aliases, missing values, overrides, complex runtime coefficient adjoints, quadrature controls and Hermitian conjugate pairs; phase-sensitive matrix/evolution checks. |
| Capture and scope | Repeated owners across distinct inputs, nested recipes, remapping, draft/edit isolation, mutable payload rejection and conflicting declaration errors. |
| Hashes | Scope alpha-renaming invariant; changed physical owner/input/order/parameters changes identity; incidental UUID generation does not. |
| IO | Native and legacy round trips, shared declaration identity, nested bound scopes, stable recipe fingerprints, unknown node/version/ID and malformed typing rejection. |
| Numerical consumers | Existing build/gate preparation/evolution tests preserve basis, QuantumToolbox dimensions, leakage and units. |
| Performance | Small/medium expression traversal, build preparation allocations and first-use compilation against baseline; ensure no tuple-length type explosion or repeated atom reconstruction. |
| Analytic stages | Exact transformation invariants; series coefficient/order and residual scaling; SW anti-Hermitian generator, block cancellation and denominator rejection; same transformation on drives/observables; time-dependent connection/units checks. |
| Transmon representation | Domain/boundary assumptions, offset charge, higher cosine terms, oscillator normalization, low-energy spectrum and drive matrix-element convergence against charge basis; distinguish approximation error from numerical truncation. |
| Stage identity | Assumption/order/map/control changes invalidate caches; mixed analytic/numerical capture, hashes and IO round trips preserve transformation history. |
| Dependencies | Resolver succeeds without unintended numerical dependency changes; supported Julia core/full suites pass after migration. |

Planned commands follow [test guidance](../../test/README.md) and the
[project guide](PROJECT_GUIDE.md). Record measured tolerances and environments in
implementation reviews; do not infer equivalence from matching printed output.

## Remaining decisions and current validation

The [Step 1 decision record](SYMBOLIC_QUANTUM_THEORY_STEP1.md) settles explicit
tensor composition, component-owned lookup, graph-local reconstruction with public
constructors, alpha-normalized recipe identity and canonical interaction discovery.
It records the audited revision and local dependency evidence. The complex runtime
coefficient-adjoint contract remains a production migration blocker requiring
supported upstream semantics; do not start replacing production storage around
an unsupported scalar workaround.

Step 1 audit and small probes are complete, including 51 passing old-backend
baseline assertions. The linked reports distinguish passing native contracts from
known blocked cases. Production source/dependency migration, performance acceptance,
core/full supported-Julia tests and the analytic-stage gates remain future work.
Documentation checks are relative-link review and `git diff --check`; no rendered
documentation or expensive notebook/optimization/evolution execution is claimed.
