# SymbolicQuantumTheory Step 1 decisions

The Step 1 architecture audit and small baseline, contract and dependency probes
are complete. Production migration remains blocked by complex runtime scalar
adjoints. No production backend or root dependency has changed.

The audit pins QuantumDevices `9c470b25afa2f5b49013aba2f85baeee138de80d` and
SymbolicQuantumTheory `403134e6f8fb44eb2bad3eb4ff81280689b856e1` (v0.1.0).
The [migration plan](SYMBOLIC_QUANTUM_THEORY_MIGRATION_PLAN.md) retains the full
mixed symbolic/numerical scope, including analytic representation changes,
controlled series/SW transformations, and transmon realization. This checkpoint
settles foundation choices; it does not reduce that scope or implement those APIs.

## Reviewed choices

| Boundary | Decision |
| --- | --- |
| Native storage | Use native typed `SQT.QExpr` with minimal component ambients and QD-owned declaration metadata. Remove persistent `Sym` storage after consumers migrate. |
| Component composition | Disjoint component maps use explicit tensor composition in declared factor order within a shared `MapContext`. Independently constructed components must first be rebound into that graph context, proposed at device registration or explicit device-owned lookup. Invalid cross-ambient `*` rejects. |
| Recipe inputs | Embed input operators into the consuming recipe ambient; `recipe.inputs` operators in that ambient retain ordinary arithmetic. Preserve bound input provenance independently of display names. |
| Standalone operators | Migrate `op(owner,name)` to component-owned operator lookup. Do not introduce an implicit global declaration registry. |
| Reconstruction | Own a graph-local declaration table. Call current public SQT constructors once per graph key, then reuse table entries. No upstream keyed constructor is required for this choice. |
| Capture and load | Reconstruct the declaration table and expression graph through public operations. Rebinding across ambients requires typed reconstruction, not blind substitution. |
| Semantic identity | Recipe equivalence/hash alpha-normalize incidental SQT UUIDs and captured scopes, while preserving physical owners, input identities and ordered supports. Native `QExpr ==` across independent loads is not guaranteed. |
| Discovery | Accept canonical native-expression discovery for interaction-specific variables. Do not attempt to recover references erased by cancellation. Preserve the explicit component parameter inventory. |
| Missing targets | Reject unused explicit defaults and controls whose targets are absent under canonical discovery. A declared symbolic variable with numerical idle value zero remains symbolic until realization; substituting idle values early must not erase runtime dependencies. |
| Scalar identities | Preserve one atomic physical `Num` selector, alias semantics and complex runtime values. No global method piracy or real/imaginary proxy-selector split. |

`Sym`, its tuple `.expr`, and its arithmetic extension methods are deliberate
representation breaks. `val`, `evaluate`, rendering and ordered lowering need
native integration with explicit supported subsets; the old `terms` helper was
internal, not exported. Preserve numerical build, projection, units and ownership
contracts rather than promising a tuple-compatible facade. The complete consumer
inventory is in [BASELINE.md](../../test/backend_migration/BASELINE.md).

Proposed migration syntax (illustrative, not a runnable implemented QD API):

```julia
# After device registration/lookup has rebound declarations to one MapContext,
# replace q1.operators["x"] * q2.operators["x"] with
SQT.tensor(q1.operators["x"], q2.operators["x"])
# Embedded inputs already share the recipe ambient:
recipe.inputs.left.operators.x * recipe.inputs.right.operators.x
# Scalar physical parameter selectors remain atomic Num values.
ν * recipe.inputs.left.operators.z
```

## Blocking upstream scalar contract

The audited native adjoint treats an ordinary real-declared `Num` coefficient as
real and removes conjugation. Substituting a complex runtime value afterward
therefore produces the wrong phase. An explicit formal `conj` can retain one
conjugation, but native adjoint does not undo it correctly, so that workaround
does not supply an involution. Genuinely complex Symbolics declarations use
real/imaginary identities and do not preserve QD's single atomic selector contract.

The next upstream task is a supported formal/runtime coefficient contract that
preserves a single atomic physical selector, an involutive adjoint, and correct
complex substitution through native construction, reconstruction and traversal.
Add the failing runtime adjoint cases as upstream regression tests and establish
that contract before migrating production declarations. QD must not compensate
through global overloads or a hidden second parameter system.

## Evidence and limits

The opt-in [probe instructions](../../test/backend_migration/README.md) link three
scripts and their reports:

- [baseline.jl](../../test/backend_migration/baseline.jl) and
  [BASELINE.md](../../test/backend_migration/BASELINE.md): 51/51 assertions pass
  on Julia 1.13.2. Independent small construction matrices cover qubit, resonator,
  fixed/tunable transmons, full-word projection, runtime complex adjoints,
  scoped capture, recipe equivalence and save/load.
- [contracts.jl](../../test/backend_migration/contracts.jl) and
  [CONTRACTS.md](../../test/backend_migration/CONTRACTS.md): native typed algebra,
  public reconstruction and scalar behavior, including explicit blocked cases.
- [dependencies.jl](../../test/backend_migration/dependencies.jl) and
  [DEPENDENCIES.md](../../test/backend_migration/DEPENDENCIES.md): isolated
  `PRESERVE_ALL` resolution and both qualified imports pass. Only SQT v0.1.0 and
  the QD dependency edge are added; existing package versions remain unchanged.

The local dependency result uses the existing ignored root Manifest and a clean
sibling SQT checkout. It is not a registered-release compatibility claim or a
production path pin. The resolver log is `/tmp/qd-sqt-dependencies.log`.

No core/full suite, documentation rendering, expensive notebook, optimization or
evolution run is claimed. Foundation migration still requires ordered lowering,
capture/hash/IO implementation, full numerical validation and supported Julia
matrix checks after the scalar blocker is resolved. Analytic stages also retain
their separate domain, transformation, denominator and transmon convergence gates.
