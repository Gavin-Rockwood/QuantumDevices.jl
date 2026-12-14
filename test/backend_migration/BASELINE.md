# Old symbolic backend baseline

This opt-in fixture freezes numerical and ownership contracts before the proposed
SymbolicQuantumTheory migration. It does not run notebook workflows, optimization,
evolution, or the full package suite. Run from the repository root:

```sh
julia --startup-file=no --project=. test/backend_migration/baseline.jl
```

The audited source revision is `9c470b25afa2f5b49013aba2f85baeee138de80d`
on `dev-add-SymbolicQuantumTheory`, package `0.2.0-alpha`. The root manifest
records Julia `1.13.2`, Symbolics `7.46.0`, SymbolicUtils `4.51.0` and
QuantumToolbox `0.50.0`. No root dependency or production source changes are
needed for this fixture.

## Public surface and consumers

`src/QuantumDevices.jl:24` exports `Sym`, `op`, `val`, `evaluate`, and `latex`
alongside `OperatorRef`. `terms` is an internal, qualified function, not an export.

| Surface | Current contract and definition |
| --- | --- |
| `Sym(expr::Tuple)` | Untyped tagged tuple wrapper; `symbolics/expressions.jl`. Tags are `:op`, `:val`, `:call`, `:power`, `:adjoint`. |
| `op(owner::Symbol,name::Symbol)` | Wraps an owner/name `OperatorRef`; `symbolics/expressions.jl`. |
| `val(n::Number)` | Scalar leaf, including `Symbolics.Num`; `symbolics/expressions.jl`. |
| `evaluate(s::Sym,parameters,operators)` | Recursively evaluates ordered operator arithmetic. Number overload evaluates scalar substitution; `symbolics/evaluation.jl`. |
| `terms(s::Sym)` | Returns ordered `(word,coefficient)` pairs, with `(reference,adjointed)` word entries and scalar `Sym` coefficients; `symbolics/terms.jl`. |
| `latex(object;labels=Dict())` | Supports Sym, physical/bound refs and Num; labels affect rendering only; `symbolics/overloads.jl`, `rendering.jl`. |

Source paths below are relative to `src/`. This inventory covers every direct
`.expr` consumer found by `rg -n '\.expr\b' src`, grouped by owning feature.

| Feature | Direct tuple consumers | Migration obligation |
| --- | --- | --- |
| Symbolic traversal/lowering | `symbolics/evaluation.jl`, `symbolics/terms.jl` | Child traversal, scalar extraction, refs, ordered words, physical ref stripping. |
| Rendering | `symbolics/rendering.jl` | Tagged node formatting and unary-minus recognition. |
| Component declarations | `Components/Component.jl`, `Components/overloads.jl` | Validate atomic owned refs, generator lookup and generator map construction. |
| Device operator access | `device/operators.jl` | Extract physical refs, reject composite operator lookup, select individual operators. |
| Recipe scope/capture | `recipes/snapshots.jl`, `recipes/interactions.jl` | Rebind scoped atoms while copying the complete expression tree. |
| Recipe identity | `recipes/control_maps.jl` | Stable canonical content for expressions inside map configuration. |
| Gate compatibility | `gates/recipes/reuse.jl` | Canonical expression content for model reuse validation. |
| Persistence | `io/device/records.jl` | Write `sym` tagged record containing the tuple. Decoder also reconstructs `Sym` and must migrate, despite not reading `.expr`. |

Other consumers depend on Sym types or the accessor/lowering surface without
reading `.expr` directly: component constructors/corrections; interaction storage
and overloads; recipe overloads; `model/{BuildNode,NumericalModel,preparation,
parameters,numerical}.jl`; `gates/recipes/{PreparedGate,construction,numerical}.jl`;
gate composition/repository/calibration; IO domain codecs; and spectral-tool
model adapters. Replace their storage/dispatch contracts deliberately when
removing Sym. Operator multiplication currently permits distinct owners; typed
tensor syntax is therefore a deliberate source compatibility decision.

## Numerical evidence

`baseline.jl` uses independent dense formulas for qubit/resonator/fixed and tunable
transmon Hamiltonians (dimensions 2, 4, 5, 5), then compares construction matrices,
spectra, owner names and save/load models. The charge matrices use explicit
diagonals and nearest-neighbor shifts, rather than package generators.

The oscillator fixture retains `|0>,|1>` from dimension 4. Complete `a*a'`
projection is `diag(1,2)`; multiplying separately projected factors gives
`diag(1,0)`, with defect norm 2. The test passes the complete word through the
existing projected-product cache. Powers 0/1/2 and ordered adjoints are checked.

The runtime fixture substitutes `.3+.7im` into a real-declared Symbolics variable
and checks conjugation and word reversal both through direct evaluation and the
runtime compiler. Default runtime compilation expects parameter callbacks
(`z => t -> value`), not raw numerical dictionary entries.

Cancellation preserves syntactic operator/parameter references in `H-H` and
returns two lowering terms. `0*parameter*A` retains the operator reference and
one lowering term, but Symbolics removes the parameter from the scalar zero.
Native canonicalization must explicitly decide whether to preserve this behavior
using declaration metadata.

The scope fixture exercises nested capture, draft scope rebinding, equivalent
recipe hashes, mutation isolation and portable save/load. Its independently
expected spectrum is `[-2.1,2.1]`. Related existing contracts were inspected in
`test/components/{components,transmons}.jl`, `test/model/{projection,scalars}.jl`,
`test/recipes/snapshots.jl`, `test/symbolics/expressions.jl` and
`test/io/device.jl`; these files are not included wholesale or reported as run.

Validation on 2026-12-14: the command above passed **51/51 assertions** in
24.8 seconds of testset time under Julia 1.13.2, using the root project. No
sandbox escalation was required. An initial run had 44 passes and one harness
error from supplying a raw complex runtime value; the final fixture uses the
documented callable convention and includes all cancellation checks. These small
checks do not establish charge cutoff convergence or full migration acceptance.
