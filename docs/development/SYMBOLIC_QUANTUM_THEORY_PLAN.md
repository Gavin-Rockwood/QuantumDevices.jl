# Replacing the symbolic backend in QuantumDevices

The target is [SymbolicQuantumTheory.jl (SQT) at ce42b83](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/commit/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0).
This commit supplies all three requested capabilities. QuantumDevices can
start the conversion without waiting for more SQT changes. The baseline is
[QuantumDevices 1267ee9](https://github.com/Gavin-Rockwood/QuantumDevices.jl/tree/1267ee9ef433d33a55a9bfb6ece9b4b4241d4796).

## Implementation status

The first stage connects native SQT expressions to the existing QuantumToolbox
accumulator. The root, documentation and demo projects pin the revision above.
`Sym` is now a compatibility alias. New code uses `DeviceExpr` internally.
The old tuple representation is read only when migrating saved expressions.

- [Declarations and inspection](../../src/symbolics/expressions.jl) preserve
  owner and input scope. [Lowering](../../src/symbolics/terms.jl) keeps each
  ordered product intact for projection. Write scalar shifts with a local
  identity, for example `n - n^0` in a Kerr correction.
- Physical values and control outputs are real. The
  [gate reuse test](../../test/gates/recipes/model_reuse.jl) drives a lowering
  operator with two real controls and checks both complex matrix elements.
- [Expression records](../../src/io/device/expressions.jl) ship with the
  representation change. The [schema 6 fixture](../../test/fixtures/schema6/quadratures)
  was written with the baseline backend. Its [migration test](../../test/io/expressions.jl)
  checks the scoped expression, its six-dimensional matrix and a schema 7 resave.

The second stage adds [recipe procedures](../../src/recipes/procedures.jl),
[derivation and replay](../../src/model/derivation.jl) and
[portable declarations](../../src/io/device/procedures.jl). The
[worked example](../src/user_guide/recipes.md#mix-symbolic-and-numerical-steps)
compares the two orders of approximation and selection.

Each stage produces the same kind of resolved recipe. The symbolic
Hamiltonian names physical operators. The operator and complete-product
assignments on that recipe fix their meaning in the current numerical
basis. Downstream code can read the same fields for both kinds of step.
The editable recipe is a declaration, so a second build can choose
different parameter values without invalidating the first result.

**Prefer symbolic → numerical.** Apply the approximation before choosing
the retained eigenstates unless an earlier numerical model should define
the basis. In a mixed recipe, a later procedure uses the original physical
operator names. The numerical calculation evaluates its complete products
in the retained basis. Computed eigenvalues and matrix elements do not
become new symbolic inputs.

For a charge-basis transmon, diagonalize on 101 charge states (`-50:50`)
before selecting the lowest few eigenstates. For example, use `states=0:2`
on the input edge to retain three levels. A later symbolic step must still
use the complete projected charge square.

The current declaration captures data bindings. Custom executable bindings
and algebra factories would need a separate trust and persistence design.
The producer record identifies package versions and the expected SQT pin.
It cannot detect every local source edit.

**Next step** — compare the SQT numerical compiler with the existing
QuantumToolbox accumulator on complete projected products, including
time-dependent gates. The compiler integration below remains a proposal.

The first physics check is a pair of coupled resonators. Can we derive an
exchange Hamiltonian from the same device as the full coupling, inspect what
was discarded, and build both models without changing the device? The second
check is a transmon whose charge square must survive two basis reductions.

## Where to start

Start with the existing QuantumDevices tests and saved bundles, then add the
pinned dependency. Use the following public interfaces from the first change
that reads native expressions.

| Available in SQT | QuantumDevices integration | First check |
| --- | --- | --- |
| [Operator properties](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/src/quantum/formalisms/canonical/transformations/selection.jl) | Read owner and scope tags with `operator_properties`. | Same local name on two owners survives copying and recipe rebinding. |
| [Ordered factors](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/test/quantum/canonical/operator_inspection.jl) | Read `operator_factors`, `is_adjoint_factor` and `is_identity_operator` after expansion. | Preserve repeated factors, adjoints and typed support before projection. |
| [Sparse compilation and QuantumToolbox](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/docs/guide/representations.md) | Pass cached `QuantumObject` bindings to `compile`. Use the native objects from `compiled_terms`. | Verify nested projection, storage, dimensions and model reuse against the current accumulator. |

The shared mailbox records the SQT responses on
[properties](../../notes/messages/20261225T005657Z_sqt.md),
[factors](../../notes/messages/20261225T005707Z_sqt.md) and
[compilation](../../notes/messages/20261225T005532Z_sqt.md).
These local notes predate the commit. The linked source and tests above
define the revision under review.

### First three changes

1. **Capture results from the current backend.** Extend
   [expression tests](../../test/symbolics/expressions.jl) for two owners with
   the same operator name and a repeated adjointed product. Reuse the existing
   [nested charge-square test](../../test/gates/recipes/recipes.jl) as the
   projection check. Save a small schema 6 fixture with a scoped interaction
   and two real drive coordinates. Check it loads in a fresh process before
   changing the writer. Keep these tests independent of `Sym.expr`.
2. **Make the independent reference a regression test.** Resolve SQT
   `ce42b83` in a clean test environment. Use two resonators with two
   and three levels, frequencies 5 and 5.2 GHz and coupling 0.04 GHz.
   Compare the full and exchange-only matrices in the same bare tensor basis
   against explicit Kronecker products. The vacuum-to-pair matrix element
   changes from 0.04 to zero. The one-excitation exchange element stays 0.04.
   Reload the procedure and repeat with a second pair of owners. Check that
   owner tags survive and that the original expression is unchanged.
3. **Connect native declarations to the existing accumulator.** Start with
   `op`, `operator_reference` and `physical_terms`. Verify the same term
   sequence before and after recipe binding, copying and removal of scope.
   Keep application-specific ownership checks in `symbolics/expressions.jl`.
   Use SQT's public inspection methods throughout. Migrate typed consumers
   together. Keep the existing accumulator temporarily so that expression
   and numerical differences can be tested separately.

## Decisions

1. Construct native `SQT.QExpr{SQT.CanonicalQuantumMechanics}` throughout.
   Keep `OperatorRef` and `BoundOperatorRef` as QuantumDevices identities.
   Remove the `Sym` tuple interpreter, arithmetic, ad hoc conjugation and
   distributive algebra. A reader for historical files is the only legacy
   expression decoder. Follow the [upstream integration note](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/docs/development/quantumdevices_analysis.md).
2. Keep atomic real `Symbolics.Num` keys. Require finite real values for
   physical inputs, including runtime targets. Write a complex coupling as
   `a_re + im*a_im`. Preserve complex coefficients, operators, states and
   internal pulse envelopes.
3. Make an SQT `@procedure` an optional, reproducible operation on a recipe.
   Record its declaration, external inputs, assumptions and result. A recipe
   with no procedure retains the full Hamiltonian. No implicit simplification,
   rotating-wave approximation, frame change or oscillator commutator.
4. QuantumDevices owns registration, names, scoped inputs, parameter resolution,
   basis selection, numerical generators, projections, tracking, solver objects
   and persistence. SQT owns expression construction, algebra, analytic
   manipulations and procedure history. Keep one path from a physical expression
   to the ordered products that QuantumDevices projects.
5. Preserve frequency units `E/h` throughout the recipe and model. Convert to
   angular units once at the existing evolution boundary. An analytic step
   assuming angular units must explicitly account for both the Hamiltonian and
   its time or carrier convention before its result enters a build.

## What changes in the current data flow

| Current source | Contract to carry forward |
| --- | --- |
| [Symbolics](../../src/symbolics/symbolics.jl), [components](../../src/Components/Component.jl), [interactions](../../src/interactions/Interaction.jl) | Local aliases identify scalar variables and operator generators. Construction checks declarations without generating a matrix. Corrections return independent components. |
| [Registry](../../src/device/operators.jl), [binding](../../src/recipes/interactions.jl), [snapshot](../../src/recipes/snapshots.jl) | Registration accepts physical operators. Each local interaction belongs to a consuming scope and an immediate input, even when that input contains several owners. Copies refresh local scope only. Registry queries preserve first occurrence. |
| [Parameter resolution](../../src/recipes/parameter_resolution.jl), [values](../../src/recipes/parameter_values.jl) | Resolve every occurrence. Shared identities must agree. Explicit build overrides win. Editable overrides, effective snapshots and the device inventory serve distinct purposes. Missing declarations can be inspected before build. |
| [Preparation](../../src/model/preparation.jl), [projection](../../src/model/projection.jl), [assembly](../../src/model/construction.jl) | Prepare children first. Collect required whole products from the root down, assemble matrices from leaves up. A composite normally adds local interactions to selected child spectra. A pure reduction inherits the selected eigensystem. |
| [Numerical conversion](../../src/model/numerical.jl), [gate preparation](../../src/gates/recipes/construction.jl), [reuse](../../src/gates/recipes/reuse.jl) | Gates request extra products before projection. Their terms leave reference diagonalization unchanged. Conversions use cached matrices in model coordinates. Reuse checks provenance and product availability. |
| [Calibration](../../src/gates/calibration/evaluation.jl), [spectral tools](../../src/utils/spectral_tools/model_adapters.jl) | Compile outside solver callbacks. Preserve both candidate rebuilding and runtime path selection. Spectral drives use the same projected products. |
| [Records](../../src/io/device/records.jl), [storage](../../src/io/device/storage.jl) | Schema 6 stored `Sym.expr` directly. Schema 7 stores versioned expression records. Schemas 1–5 have separate migrations. Recipes, object nodes, calibration snapshots and attached analysis can contain expressions. |

Recipe equivalence, control-map derivation comparisons, generator indexing,
gate composition and display now share native expression inspection.

## Ordered recipe steps

The [recipe implementation plan](RECIPE_IMPLEMENTATION_PLAN.md) describes
the constructor mapping, basis changes, execution order and tests.

SQT's `@procedure` passes the current expression to each `@step`. A device
recipe needs to pass along the basis and operator assignments as well.
Consider a transmon in 101 charge states. Rewriting the charging term and
then retaining three states uses the low-energy subspace of the rewritten
Hamiltonian. Reversing the steps uses the original low-energy subspace.
The final symbolic expression can be identical in both calculations.

As a diagnostic example, double the coefficient `EC` from 0.25 to
0.50 GHz at `EJ=18` GHz and zero offset charge. This deliberately large
change makes the basis dependence easy to see. Direct diagonalization of
the tridiagonal charge Hamiltonian on `-50:50` gives these transitions.

| Order of steps | Basis for the final three states | First transition, GHz |
| --- | --- | ---: |
| Rewrite, then retain | Lowest three eigenstates at the new `EC` | 7.95006 |
| Retain, then rewrite | Lowest three eigenstates at the original `EC` | 8.72194 |

The second calculation diagonalizes `P' * H_new * P`, with columns of
`P` taken from the original eigensystem. The difference is truncation
error relative to the new full-space spectrum.

Use the existing constructors as the reference.

~~~julia
symbolic = Recipe(device, [q], approximation)
low = Recipe(symbolic; states=0:2)
model = build(device, low)
~~~

The following macro defines an ordinary Julia function returning the
same recipe declaration.

~~~julia
@model_recipe low_levels(q) begin
    @step symbolic approximation
    @step retain 0:2
end

low = low_levels(device, q)
~~~

The first argument to the generated function is the device. Parameters in
the header identify components in order, as SQT binds algebra arguments.
Calling the function constructs a declaration without running a procedure
or generating matrices. `graph(device, low)` describes the plan,
`derive(device, low)` inspects its formulas, and `build(device, low)`
performs the numerical work. Record the resulting recipe tree in the
existing format. Loading it requires neither the macro nor the function.

### Step semantics

| Operation | Effect on the formula | Effect on operator assignments |
| --- | --- | --- |
| Symbolic procedure | Apply the SQT steps to the current expression, expanding shorthand for evaluation. | Keep physical names and basis. Request any additional complete products before projection. A new algebra needs explicit assignments before numerical use. |
| Retain states | Keep the expression in physical names. | Diagonalize the current Hamiltonian if necessary, select the requested states and project each complete product. |
| Combine inputs | Sum the input Hamiltonians and add only the interactions introduced here. | Embed the inputs in their ordered tensor product. Keep names scoped to their owners. |

For example, the reverse ordering corresponds to
`retained = Recipe(device, [q]; states=Dict(q => 0:2))` followed by
`Recipe(retained, approximation)`. Distinguish this from a component
recipe with both a procedure and `states`. The latter selects the
**inputs** before applying the procedure at the consuming stage.

`Recipe(upstream, procedure)` preserves the input's construction basis
when there is no state selection or added interaction. Keep each
procedure's history and share the matrices for successive steps in that
basis. Combine independently defined branches through named inputs.

### First implementation checks

1. Compare the generated and handwritten trees with `recipe_equivalent`.
   Check algebra order, graph output, history and a save/load round trip.
2. Verify both orders of charging-energy substitution and retention against
   independent 101-state calculations. Check the projected charge square
   as well as the final transition frequencies.
3. Count numerical calls for consecutive symbolic operations. Inspecting a
   recipe must call no generators. During a build, only an explicit basis
   request or the final numerical result should require a diagonalization.
4. Combine two independent three-level branches. Check that the coupled
   basis has nine states and each interaction occurs once. Reuse the
   resulting model for a gate without repeating the symbolic steps.

## Recipe workflow

For two resonators registered as `:left` and `:right`, let `coupling` be
$g(a+a^\dagger)(b+b^\dagger)$. The two terms that simultaneously create or
destroy excitations are the terms to discard. This example assumes a real
coupling, near resonance and coupling weak compared with the sum frequency.
The procedure records a choice of approximation. It provides no error bound.

~~~julia
using SymbolicQuantumTheory: @procedure, expand, set_zero

@procedure exchange_only(l, r) begin
    @step expand
    @step set_zero (l.a*r.a) (l.a'*r.a') exact=true
end

full = Recipe(device, [left, right]; interactions=[coupling])
exchange = Recipe(device, [left, right], exchange_only; interactions=[coupling])
result = derive(device, exchange)
~~~

`result.input` contains the full interaction. `result.output` should retain
$g(a^\dagger b + a b^\dagger)$ and both bare terms. `result.history.steps`
explains the difference. `build(device, exchange)` uses the derived expression.
The original `full` recipe remains usable. To operate on an already captured
upstream recipe, use `Recipe(full, exchange_only)`. This preserves the
product basis and avoids diagonalizing the full interaction first. Use
`Recipe(full, exchange_only; states=0:2)` to request the three lowest
eigenstates of the full model as the basis for the rewrite.

Use `mode=:same_basis` for an effective Hamiltonian in the original operator
coordinates. This is an explicit assertion about the procedure, checked for
unchanged operator declarations during preparation. Use `mode=:analysis` for
a change of representation, a time-dependent frame or a formal calculation.
It supports inspection and further symbolic derivation. A numerical build
must reject a branch containing an analysis-only stage before any generators
run. An arbitrary user operation can conceal a change of frame, so the mode
cannot be inferred reliably from the output atoms.

### Declaration, application and replay

The [SQT procedure API](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/docs/guide/procedures.md)
separates a declaration from one execution. Algebra arguments are positional
`QAlgebra` instances. `procedure_bindings` lists external names. Saved YAML
contains the declaration and names. The application must capture their values.
`ProcedureHistory` is mutable and records steps, local algebras and ordered
definitions. Substituting the history restores shorthand coefficients only.
Recover discarded terms from the captured input.

| File and proposed signature | Caller, result and validation |
| --- | --- |
| `src/recipes/procedures.jl` · `capture_procedure_for_owners(source, owners; systems=nothing, bindings=(;), assumptions=(), mode=:same_basis)` | Infer algebra arguments in component order unless the caller supplies `systems`. For a procedure with no algebra arguments, select none. Capture canonical declaration text and copies of bindings using SQT’s procedure API. Reject missing or extra names, repeated owners, unsupported syntax and values that cannot be captured. Replay requires no file lookup. |
| `src/recipes/construction.jl` · `Recipe(device, components, procedure; kwargs...)`, `Recipe(upstream, procedure; kwargs...)` | Accept the SQT procedure directly. Store its validated declaration on this recipe stage. Keep numerical forms without a procedure. Use the inherited form to add a stage to a lower-level `Leaf` or `Combine`. |
| `src/recipes/procedures.jl` · `procedure_systems(spec, components, owners)` | At derivation, resolve each selected physical owner within this node, in the requested order. Return a tuple of scoped SQT algebra instances with the same atomic declarations as the input Hamiltonian. Reject absent or ambiguous owners. Group aliases never merge independent algebras. |
| Same file · `bind_procedure_input(H, systems; path)` | Match each participating physical atom by ownership tag to the corresponding algebra member. Return `SQT.substitute(H, replacements)` from a single simultaneous mapping. Reject foreign scopes, missing declarations and incompatible local rules. Preserve the original input. |
| Same file · `run_procedure(spec, H, systems; path)` | Rebuild the callable using `SQT.load_procedure` and the captured bindings. For algebra arguments call `p(bind_procedure_input(H, systems; path), systems...)` once. For no systems call `p(H)`. Return a fresh `(; input=H, output, history, expanded=SQT.substitute(output, history))`. Include occurrence path and procedure name in errors. No global lookup or numerical work. |
| `src/model/derivation.jl` · `derive(device::QuantumDevice, recipe::Union{Recipe,Symbol})` | Public inspection. Snapshot and visit occurrences bottom up, with no generators, diagonalization or dimension cap. Return the node's four fields above plus ordered `inputs` by alias. An unchanged node has identical expressions and `history=nothing`. Return fresh histories on each call. |
| Same file · `derive_node(definition, children, components; path)` | Shared by inspection and preparation. A leaf contributes its component Hamiltonian. A composite adds each child's expanded output and only its own validated physical interactions. Run the local procedure once, before numerical substitutions and product collection. No evaluation in `show`, `graph`, hashing, registration, loading, solver callbacks or optimizer iterations. |
| Same file · `validate_derived_hamiltonian(result, owners, variables; path)` | Build preparation checks operator role, supported polynomial form, declared systems and operators, real physical input identities and discharged domain conditions. Return the executable expression. Report any unresolved shorthand, new free variable, guard or unsupported object before generating matrices. |

**Binding affects the physics.** In the exchange example, the unbound
annihilation operator compares equal to the corresponding algebra member
and has identical ownership tags. SQT's exact selectors still check the
algebra scope. Invoking the procedure on unbound input left the
vacuum-to-pair coupling at 0.04 GHz. Explicit substitution before execution
removed it while retaining the 0.04 GHz exchange. Never skip the substitution
based on equality or a hash. Apply the same step during replay.

Separate recipe input scoping from SQT algebra binding. Validate and remove
the recipe's local scope first. Then bind the physical atoms to the procedure
systems. For same-basis output, restore validated physical declarations
before passing the coefficients and operators to the next node. Test a
second procedure at the parent against the expected matrix. A structural
equality check alone cannot detect a stale algebra binding.

Use the captured declaration as the authoritative program, including during
the first run. A macro closure can refer to mutable globals. A YAML declaration
alone cannot reproduce those globals. Capture physical variables by identity,
constants by value, and simple relation declarations with their premises.
Assumptions describe the validity regime. To affect algebra, pass relations
explicitly to the relevant steps. Check concrete predicates where supported
and expose unevaluated assumptions in the derivation. Never infer validity
from a successful rewrite.

For a procedure that names coefficients with `parameterize`, expose the named
formula and ordered definitions for inspection. Use the fully substituted
formula downstream, including for time-varying controls. Keep the physical
declaration inventory even when the procedure eliminates a variable. Limit
runtime selectors and control targets to dependencies of the executable
Hamiltonian plus gate terms. Never expose a derived frequency as an independent
fit parameter by accident.

**Representation changes need an explicit physical choice.** A procedure can
introduce an oscillator in `history.algebras`, as in the upstream quartic
transmon example. Allow this in `derive`. An ordinary build can only realize
operators with declared generators in its actual coordinates. For a changed
basis, construct a new effective component with its own space, dimension,
generators and explicit substitution of the derived operators. Keep the
derivation as provenance. Never assign charge-basis matrices to oscillator
symbols by name. Automatic basis synthesis is outside this conversion.

The procedure acts on the reference Hamiltonian. Gate additions, measurements
and downstream couplings remain explicit. A same-basis term selection leaves
the original observables available. For a frame change or unitary elimination,
derive the transformed observables with the same generator and order and
declare them explicitly. A reference-only recipe must decline a changed frame
or representation it cannot bind consistently. Do not apply a Hamiltonian
filter blindly to a drive. Record this distinction in the user guide.

## Implementation contracts

Paths below are relative to `src/`. Each row describes a proposed function
or a revised existing method. Unless marked as mutating, these operations
return new values or read existing storage. Constructors capture owned data.
Only file APIs read or write bundles. Keep explicit includes in feature entry
files and export public names deliberately in `QuantumDevices.jl`.

| Entry file | Include and type changes |
| --- | --- |
| `symbolics/symbolics.jl` | Load parameters, expressions, new inspection, terms, evaluation, rendering and remaining local overloads in dependency order. |
| `recipes/recipes.jl` | Load new `procedures.jl` after snapshot storage and before `CompositeRecipe.jl`. Add optional `procedure` on `CompositeRecipe` and `derivation` on `ResolvedRecipe`. Keep the old constructor arities. |
| `model/model.jl` | Include `derivation.jl` before preparation. `BuildNode` carries temporary procedure results. Store the effective expression, operator assignments and complete products on each `ResolvedRecipe`. Expose those same objects on `NumericalModel` alongside its numerical Hamiltonian and eigensystem. |
| `io/device/device.jl` | Register expression and procedure codecs alongside scalar records. Decode domain objects only after loading the applicable codec definitions. |
| `QuantumDevices.jl` | Export `derive` and `replay_derivation`. Import `@procedure` directly from SQT in examples. Avoid re-exporting the general SQT vocabulary. |

### Native operators and parameter identities

Use `import SymbolicQuantumTheory as SQT` to keep names such as `evaluate`,
`operator`, `tensor` and `tr` qualified. Use the internal alias
`DeviceExpr = SQT.QExpr{SQT.CanonicalQuantumMechanics}`. Define no arithmetic
or display methods on foreign types. Retain `Sym` as a documented transitional
type alias for one release. Remove the tuple constructor and `.expr` access.
Keep `op`, `val`, `evaluate`, `latex`, `component_parameters` and
`component_operators`. Native scalar arithmetic replaces most uses of `val`.

| File and signature | Purpose, caller and checks |
| --- | --- |
| `symbolics/parameters.jl` · `is_parameter(x)`, `physical_value(x)` | Require an atomic real Symbolics variable and a finite concrete real value respectively. Exclude `Bool`, symbolic numbers, complex values even with zero imaginary part, and nonfinite values. Keep the existing broader finite-number predicate for genuinely complex data. |
| Same file · `validate_parameter_values(values; allow_missing=false)` | Used by components, corrections, interactions, device defaults, leaf captures, overrides, resolved snapshots and IO. Check each key and value with a path or identity in errors. Permit `missing` only for unresolved declarations and views. Check before any narrowing conversion. |
| `symbolics/expressions.jl` · `operator_space(owner::Symbol)`, `op(owner::Symbol, name::Symbol)`, `bound_operator(ref::BoundOperatorRef)` | Create a dimension-free SQT Hilbert space per physical owner. Tag each atom with immutable `SQT.Property(:QDRef, owner, name)` or a distinct bound property carrying scope, input and physical identity. Equality must survive reconstruction. Keep dimensions in generators and selection requests. No global registry or printed-name parsing. |
| Same file · `operator_reference(atom::DeviceExpr)`, `operator_identity(owner::Symbol)`, `val(x::Number)` | For a named atom, filter `SQT.operator_properties(atom)` by `.predicate` for exactly one `:QDRef` or `:QDBoundRef`. Validate its ordered `.parameters` against the expected declared atom, space and owner. Return the physical or bound reference. Use SQT's identity map for the space and native scalar construction for numbers. |
| `symbolics/{expressions,evaluation}.jl` · `expression_atoms(expr)`, `refs(expr, kind)`, `map_operators(f, expr)` | Visit declarations in written order without distributive expansion. Return unique named atoms in first occurrence order, reference or parameter sets, and a rebuilt native expression respectively. Inspect real and imaginary coefficient parts. Preserve repeated occurrences in simultaneous substitution. Use public property access and keep operator discovery separate from product extraction. |
| `Components/Component.jl` · `component_operators(name, declarations=NamedTuple(); kwargs...)`, `component_algebra(component::Component)` | Return existing string-keyed operators and generators. Build a rule-free `SQT.QAlgebra(space; operators=...)` from those same unbound atoms for procedure arguments. Normalize member names deterministically. Maintain dictionary access for custom keys, and diagnose reserved algebra member names when an algebra is requested. |
| `Components/corrections.jl` · `apply_correction(component, expr::DeviceExpr; parameters=Dict(), operator_generators=Dict())` | Validate the union of new and previous declarations. Require one generator per new same-owner operator and fresh finite real defaults. Preserve metadata and source immutability. |
| `interactions/Interaction.jl` · `Interaction(name, expr; metadata=(;), parameters=Dict(), defaults=parameters)` | Normalize native expressions or numbers. Preserve defaults keyed by actual scalar identity. Detect distinct variables that would overwrite one another in a string-keyed view. Keep ambiguity failures for name lookup. |

Use `SQT.Property(:QDBoundRef, scope, input, owner, name)` for bound
references. Check the tag shape, then compare with the reconstructed
declaration. SQT normalizes properties, so never assume the ownership tag
comes first or is the only property. Reject missing, ambiguous and forged
tags. A composite, an explicit adjoint, an identity or a typed zero cannot
be passed directly to `operator_properties`.

Use `SQT.is_hermitian` and `SQT.is_unitary` only as optional symbolic
diagnostics under the stated relations. A false result means the property
is unproven. Preserve the numerical checks and cleanup after projection.

Update all four constructors under `Components/constructors/`. For both
transmons write the charging term as `4EC*(N - ng*I_q)^2` with a typed
identity. The current `jump` is the sum of the two charge shifts, so
the Josephson term is `-EJ*jump/2`. The procedure example upstream uses
the cosine itself. Keep that factor of two explicit. Preserve the flux
formula, odd charge dimension and existing matrices. For finite resonators
keep independent `a` and `n` declarations. An infinite oscillator identity
can destroy the boundary term of a truncated product.

### Recipes, identity and inspection

| File and signature | Purpose, caller and checks |
| --- | --- |
| `device/operators.jl` · `physical_operator(expr::DeviceExpr)`, `get_operators(interaction)` | Maintain physical lookup from single bound or unbound atoms and owner-ordered unique results. Change `OperatorRegistry` declaration values to `DeviceExpr`. Registration still rejects bound inputs. |
| `recipes/interactions.jl` · `bind_interaction_expression(expr, recipe)` | Map every physical reference to the unique owning immediate input. Reject foreign scopes, unknown local names and ambiguous ownership. `recipes/overloads.jl` must issue the same tagged bound atoms for input property and index access. |
| `recipes/snapshots.jl` · `copy_expression(expr, old_scope, new_scope)`, `copy_recipe_tree(device, source, frozen; components=Dict{Symbol,Component}(), name=nothing)` | Refresh only matching scope tags, including expression-valued bindings. Capture the procedure with the owning occurrence. Preserve grouped input aliases, captured defaults and editable drafts. |
| `symbolics/inspection.jl` · `physical_expression(expr)`, `expression_key(expr, scopes)` | Strip validated binding tags for numerical use. Build structural keys from typed scalar content, ordered operations, owner references and normalized scopes. Distinguish physical identity from input identity. Never use pretty printing or algebra-object addresses. |
| `recipes/equivalence.jl` · `_recipe_key(spec::NamedTuple, scopes)`, `_recipe_key(expr::DeviceExpr, scopes)` | Include mode, ordered systems, canonical procedure text, bindings and assumptions in comparison. Use the same content in `recipes/control_maps.jl` and `gates/recipes/reuse.jl`. Verify scope validity before normalization. SQT expression equality alone omits local algebra bindings. |
| `recipes/inputs.jl` · `recipe_stage_operation(definition, sources)` | Return `:derive` for a procedure stage even with one input and no new interaction. Update `recipes/graph.jl`, `recipes/display.jl`, selection ordering and tracking to distinguish this from a pure reduction. Inspection describes the operation without executing it. |
| `model/construction.jl` · `get_hamiltonian(device, recipe)`, `get_hamiltonian(model)` in `model/overloads.jl` | Return the effective physical expression, with derived coefficients restored. The device form uses symbolic derivation without numerical lowering, matrices or dimension limits. The model form reads captured data. Use `derive` for named formulas and step history. |

Restrict buildable expressions to the canonical polynomial subset with
declared atoms, identities, scalar weights, sums, products, adjoints and
nonnegative integer powers. Normalize scalar division into the coefficient.
Analytic procedures can use richer intermediate objects. Reject unsupported
final operator functions, unresolved labels and held expressions at the
numerical boundary with the recipe path. Do not silently simplify against
extra local rules. Require procedures to make such rewrites explicit.

### Whole products and matrix compilation

The numerical problem is that $P^\dagger ABP$ can differ from
$(P^\dagger AP)(P^\dagger BP)$. This also applies when $A$ and $B$
belonged to different components of a jointly reduced input. SQT's
[matrix compiler](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/src/quantum/formalisms/canonical/compilation/compile.jl)
accepts complete **single-space** products and can multiply individual factors
when a binding is absent. QuantumDevices must require a complete cache hit
before compilation.

| File and signature | Purpose, caller and checks |
| --- | --- |
| `symbolics/terms.jl` · `physical_terms(expr::DeviceExpr, owners; max_terms=4096, path="target")` | Accept the allowed owners from the node or model. Validate support and domain conditions. Use `SQT.terms(SQT.expand(expr; max_terms))` without grouping. Read `SQT.coefficient(term)` and return ordered `(word, coefficient)` pairs. Preserve symbolic and complex weights. Report unsupported factors and expansion limits with the node path. |
| Same file · `operator_word(term::DeviceExpr)` | Iterate `SQT.operator_factors(term)` in written order. Validate each identity's support before omitting it with `SQT.is_identity_operator(f)`. Set `adj = SQT.is_adjoint_factor(f)` and look up `operator_reference(adj ? f' : f)`. Return a tuple of `(OperatorRef, adj)` pairs, preserving repeats. SQT has already reversed an ordinary adjointed product. |
| Same file · `validate_term_support(term, owners)` | Check the declared owner spaces against `SQT.domain` and `SQT.codomain` before dropping identities or zero terms. Report foreign spaces even when a scalar prefactor vanishes. Scalar-only terms have no operator support. |
| `model/preparation.jl` · `prepare_captured_node(definition, components; enforce_limits=true, path="target")` | Store effective native Hamiltonians and lowered terms on `BuildNode`. Retain local interaction terms separately for ordinary composition. Derive once per occurrence, share the result with inspection logic, and validate all operators before numeric work. Keep the full physical input resolver in `model/parameters.jl`. |
| `model/projection.jl` · `collect_required_products!(node, downstream=Set{Tuple}())`, `projected_products(models, projectors, required)` | Mutate only the disposable tree's demand sets. Include executable words, public operators and downstream gate requests. Partition by child ownership in order, multiply on the leaf, project each complete child word once and tensor in input order. Check QuantumToolbox dimensions. |
| `model/compilation.jl` (new) · `compilation_inputs(terms, products, unit, values, free)` | Check every required physical word in the complete-product cache before numerical substitution, including words whose weight vanishes at the reference point. On one temporary space of dimension `d = size(unit, 1)`, bind each distinct nonempty word to a distinct native atom with its cached `QuantumObject`. Use the space identity for the empty word. Return the weighted expression, space, bindings and relevant parameter subset. Missing products require rebuilding. |
| Same file · `compile_hamiltonian(terms, products, values, free, unit; scalar=1, energy_shift=0, herm_check=1e-9, coefficient_bindings=nothing, auto_time_dependence=true)` | Call `SQT.compile` with explicit fixed and free inputs, `max_dims=d`, storage policy, scale, shift and threshold. For a static result return `plan()`. With selected runtime inputs adapt the callbacks in `SQT.compiled_terms(plan)` and construct `QobjEvo` from its native operators. Preserve the dynamic return type even if every driven term vanishes. |
| `model/construction.jl` · `assemble_composite(node; dressed_threads=nothing, tracking_threads=missing)` | For unchanged stages keep the selected spectra plus new interaction path. For a procedure stage compile its **entire** effective Hamiltonian from projected products. Use the selected child spectra as `initial` and `H_eff - initial` as the tracking ramp increment. Pass `H_eff` as the final reference. Never add the inherited energy twice. |
| `symbolics/evaluation.jl` · `evaluate(expr, values, operators)` | For explicitly supplied operators already in common coordinates, evaluate complete words there. Preserve scalar results and typed identity dimensions, including `A^0`. Validate compatible dimensions. Model callers must use the projected cache path. |

A scalar has no factors. A typed identity retains its system, including in
`A^0`. A typed zero can still appear among the factors. Check domain guards
before treating a coefficient as zero, then omit proven-zero summands before
asking for named operator properties. Keep the declaration inventory and
selector validation independent of this pruning. Reject held powers,
unexpanded sums inside a product and held adjoints of composites. Test
`g*A*B'*A`, `(A*B)'`, `(A*B)^0` and a guarded zero explicitly.

**Preserve the basis.** The temporary space is private to one compilation.
It keeps one operator per complete cached word, including words that span
components already projected together. This prevents a second tensor
embedding or an implicit multiplication of truncated factors. The physical
SQT expression and product cache remain on the model. Retain the fast
default `copy(model.H)` path, tracked vacuum lookup and recompilation from
raw products for custom cleanup. Validate selectors against the public
parameter view before passing only used identities to SQT.

**Use the [QuantumToolbox extension](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/ext/SymbolicQuantumTheoryQuantumToolboxExt.jl).**
Supply the original `QuantumObject` bindings directly. Compare every binding's
input and output dimensions with `unit`, including subsystem order. A
single SQT space can retain QuantumToolbox dimensions `([2,3],[2,3])`.
For an identity-only or empty sum supply the native identity binding so the
compiler has a QuantumToolbox object from which to infer the dimensions.
Test a fractional driven identity and the all-zero case. Driven
`compiled_terms` promotes the operators to a common complex floating-point
type. A static result can retain its original numeric type. Verify that
mutating a returned matrix cannot change the model or the plan.

**Storage and limits.** Enforce QuantumDevices dimension limits first.
SQT's `max_dims` defaults to 1000 for the whole layout, including sparse
plans. Pass the validated positive dimension `d`, even when a recipe uses
zero to disable its own limit. With `storage=:auto`, all-sparse bindings
stay sparse and mixed inputs become dense. Prefer automatic storage for
uniform inputs. For an otherwise sparse model with a dense identity or
other known sparse operator, explicitly choose `:sparse` after checking
the expected density. Keep genuinely dense reductions dense. SQT requires
dense storage for matrix `exp`, `sin` and `cos`. The initial buildable
subset excludes these operator functions.

Compare compile-time and callback allocations on sparse leaves, dense
reduced models and many-term gates. SQT's default `herm_check=0` differs
from QuantumDevices' `1e-9`. Pass the requested value explicitly. Include
a defect near the threshold because inconclusive sparse bounds can trigger
a dense singular-value decomposition on the nonzero rows and columns.
Keep the current accumulator over native terms until these comparisons and
the projection and reuse tests pass. No additional backend selector is needed.

SQT separates constant offsets in coefficients such as `x + 2`. The current
compiler can leave the sum in one callback. Compare final matrices with
`herm_check=0` first, then check near-threshold cleanup after scaling at
default and custom tolerances. Resolve any observable change before removing
`split_coefficient` and `residual_coefficient_function`. Verify the transition
against `test/model/scalars.jl`, including signs, adjoints and nonlinear flux.

### Real controls and numerical callers

For a non-Hermitian operator $A$, define `z = a_re + im*a_im` and add
`z*A + (z*A)'`. The two real controls produce
$a_{\rm re}(A+A^\dagger)+i a_{\rm im}(A-A^\dagger)$.
Each target has its own identity, baseline, path and calibration coordinate.
Use existing `Control` objects. Do not silently split names or take a real
part. A pulse with a complex internal DRAG envelope and a real carrier-mixed
output remains valid. For an unmixed complex waveform supply two real
quadratures. Pulse-only evaluation and stored complex amplitudes remain
available independently of the physical input contract.

| File and signature | Purpose, caller and checks |
| --- | --- |
| `model/numerical.jl` · `make_hamiltonian(model, free_parameters=Num[]; auto_time_dependence=true, scalar=1, remove_vacuum=false, herm_check=1e-9)` | Retain exact caller keys, including mixed symbols, strings and identities. Reject duplicate, ambiguous or unknown selectors. Preserve value versus time-function policy. A complex global `scalar` is still valid. |
| `model/compilation.jl` · `bind_coefficient(callback, bindings)` | Wrap SQT's `(values,t)` coefficient for model or gate callers. Provide a read-only per-call dictionary view keyed by physical identities whose lookups invoke the captured accessor on `(p,t)`. Compile SQT with numeric runtime values for this view. Avoid copying whole pulse dictionaries or sharing mutable workspaces across threads. Validate only requested target values. |
| `gates/recipes/Control.jl`, `routing.jl` · `Control(name, target, pulse; relative=true)`, `_control_baseline(control, values)` | Preserve Boolean relative policy separately from finite real baselines. Validate captured named baselines, direct outputs and mapped voltages. Reject identifiable complex routes at setup. Check custom callable outputs at evaluation, reporting the target and time. |
| `gates/recipes/construction.jl` · `build(device, gate::GateRecipe; parameters, dressed_threads, tracking_threads)` | Store native expressions in `PreparedGate.terms`. Collect added words before assembly and resolve against the active reference. Only the recipe reference undergoes the procedure. Keep validation consistent in `gates/repository.jl` and `gates/composition/merge.jl`. |
| `gates/recipes/numerical.jl` · `_compile_gate(model, gate, extra, values; scalar, remove_vacuum, herm_check, runtime, free_parameters)` | Retain existing defaults. Use `_compile_gate_bindings` for pulse paths and map rows, or candidate callbacks for rebuilt controls. Both use the same numerical compiler. Keep pulse paths distinct from physical selectors. Preserve automatic duration, stop times and endpoint checks. |
| `gates/recipes/reuse.jl` · `_check_reuse_recipe(recipe, captured, downstream, known)` | Compare procedure declaration, mode, bindings, assumptions and existing basis-defining declarations. Check the recorded derivation input against device-aware source declarations when available. Without a device retain the saved physical context. Reject a different derivation or missing product with a rebuild diagnostic. Never rerun a procedure just to compare recipes. |
| `utils/spectral_tools/model_adapters.jl` · `_projected_drive_operator(model, expr::DeviceExpr)` | Validate scope and use the shared static cache path with cleanup disabled. Update `find_resonance` dispatch. Preserve labels, carrier convention and fixed basis. |

Audit `gates/calibration/{calibration,evaluation,parameterization}.jl`,
`gates/evolution/`, control-map diagnostics, detached gates and saved
validation. Route every reference check through the same physical identity set.
Keep optimizer coordinates real, projections independent of candidate edits,
and full retained-space evolution. Never call a procedure in the solver or
inside a calibration objective that reuses a prepared model.

### Storage, rendering and reproducibility

Write bundle schema **7**. Continue reading the schema 6 object graph and the
legacy device schemas 1–5. Keep integrity validation, source opt-in, native
checkpoint checks and staged publication in their current order.

| File and signature | Purpose, caller and checks |
| --- | --- |
| `io/device/expressions.jl` (new) · `_encode_expression(expr, writer, path)`, `_decode_expression(record, reader, path)` | Write and read a versioned whitelist of native operations, typed identities, physical and scoped references, and existing scalar records. Preserve operand order, variable metadata and scope interning. Reconstruct through validated constructors. Reject unknown or unrepresentable nodes. Never persist compiler plans, internal SQT caches or display strings. |
| Same file · `_decode_legacy_expression(record, reader, path)` | Decode historical `sym` records directly into native expressions. Handle `op`, `val`, ordered arithmetic, scalar division, adjoints and powers. Resolve old scalar offsets with the proper identity. Preserve historical explicit conjugation. Validate original IDs before decoding. No legacy runtime type. |
| `io/device/procedures.jl` (new) · `_procedure_record(spec, writer, path)`, `_restore_procedure(record, reader, path)` | Store canonical SQT YAML as data, mode, ordered systems, external binding records, assumptions and producing SQT version/revision. Validate syntax and names without calling `load_procedure` during bundle loading. Use existing trusted codecs for custom algebra factories, functions or unsupported relation payloads. Refuse unrecorded closures. |
| `recipes/procedures.jl` · `derivation_record(result, spec)` | At build capture the defining input, ordered algebra member declarations, named and executable outputs, ordered shorthand definitions, stage ranges, step identifiers and environment alongside each affected `ResolvedRecipe`. Freeze by value. The mutable SQT history stays local to `derive`. Use captured data for display, saved gates and replay comparisons. |
| `model/derivation.jl` · `replay_derivation(model::NumericalModel; path=())` | Explicitly rerun a recorded stage against its captured symbolic input and algebra declarations. Return the fresh result and structural comparison with stored output and definitions. Report environment drift or first disagreement. Do not update the snapshot. |
| `symbolics/rendering.jl` · `latex(expr::DeviceExpr; labels=Dict())` | Prefer SQT rendering for native algebra. Retain the QuantumDevices label adapter for owner and input annotations, raw LaTeX and escaped text. Resolve labels by identity. Use supplied IO in domain displays. A bare SQT atom may print only its local name. |

Update `io/device/{manifest,storage,tree,records,recipes,domain,validation}.jl`
and register new files in `io/device/device.jl`. Treat schemas 6 and 7 as
node-based. Restore older recipes with `procedure=nothing` and no derivation.
Update every stored `ResolvedRecipe`, including the `Val(:stored)` path.
Keep scope IDs local to the reader and account for procedures in content
interning. Include SQT in environment compatibility checks. Never execute a
saved procedure implicitly while opening a device. The restricted SQT loader
can invoke supplied bindings when rebuilding the callable.

Legacy complex **physical inputs** require care. Normalize a finite value with
exactly zero imaginary part to a real number only in an old physical-value
slot and add a migration notice. For nonzero imaginary parts report the path,
identity and required two-input rewrite. Never discard a quadrature, guess how
an old control splits or alter a historical calibration. Preserve complex
matrix entries, scalar literals, pulse payloads and artifacts. Old gates with
an unmixed complex target must produce an actionable diagnosis before use.

## Delivery sequence and tests

1. **Pin and establish reference cases.** Add the SQT UUID
   `e9478f29-3415-49ea-bbc4-25a80958427f` to the root project. Use the audited
   Git revision `ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0` through
   `[sources]` during development and a compatible release
   when available. Verify clean root, test, docs, demo and downstream resolution
   without sibling paths. Supply source information in each active environment
   that needs it. The current local manifest matches SQT's exact Symbolics
   7.46.0, SymbolicUtils 4.51.0 and TermInterface 2.0.1 pins. This does not
   prove clean resolution. SQT declares QuantumToolbox as a weak dependency
   compatible with 0.50, 0.51 and 0.52. The local 0.50.0 fits. Test that
   the extension actually loads in each environment. The demo now allows
   QuantumToolbox 0.50–0.52 and requires Julia 1.11 or later in the 1.x series.
   Capture small analytic matrices, old bundle fixtures and allocation baselines
   before deleting any implementation.
2. **Switch the representation in one integrated change.** Wire the native
   declarations, inspection, binding, identity and ordered terms across the
   source tree. Switch all concrete field types and typed empty vectors.
   Keep the existing numerical accumulator working over native coefficients
   during this step. Remove tuple walkers and overloaded arithmetic. Test
   `test/{symbolics,components,device,recipes,display}/` for names, foreign
   scopes, grouped owners, copies, corrections, shared variables, scalar-only
   terms and two equal printed names with distinct identities.
3. **Add procedures and replay.** Register `test/recipes/procedures.jl`.
   Test the exchange example with unequal frequencies and nonunit coupling,
   exact full-versus-effective matrices and a second upstream occurrence.
   Test nested `parameterize` dependencies, a changed binding after capture,
   a rejected missing binding, changed procedure order, a new algebra with no
   generator, and a test operation that counts calls. Verify ordinary projection
   inherits tracking while a procedure stage recomputes it. Compare the
   captured output to a fresh replay in another session.
4. **Switch numerical conversion after parity checks.** In `test/model/`
   compare analytic charge, flux, Pauli and resonator results, nested
   projections, ordered adjoints, noncontiguous labels, grouped products,
   missing caches, vacuum shifts and cleanup. Explicitly show a case where
   multiplying projected factors gives a different answer. Compare storage,
   compilation allocations and repeated callback allocations. Retire remaining
   local coefficient compilation once the numerical and memory checks pass.
5. **Exercise every gate path.** Replace tests supplying a complex value for
   one physical symbol with a rejection and a positive two-control example.
   Use a non-Hermitian lowering operator to detect a wrong imaginary sign and
   a Hermitian charge drive to test cancellation. Cover direct, mapped, cached,
   prepared, composed, calibrated and detached gates, phase-sensitive evolution
   and spectral drives. A known rotation must detect missing or doubled
   $2\pi$. Preserve existing independent complex pulse tests.
6. **Ship storage and documentation with the public cutover.** Add
   `test/io/expressions.jl` and `test/io/procedures.jl` for every supported
   schema, standalone object roots, corrupt tags, missing bindings, stale
   environments, old complex values, nested scopes and saved calibration
   contexts. Assert zero procedure calls on load. Update `io/precompile.jl`,
   the project guide, symbolics, recipe, model, gate and persistence guides,
   API reference, `docs/make.jl` and affected Literate tutorial sources.
   Include the custom component migration and an inspectable approximation.
   Preserve unrelated notebooks and generated outputs.

Register new tests explicitly in `test/runtests.jl`. Run focused fixtures
first, then core and full package tests on the CI Julia versions with four
threads. Run the ordinary documentation build. Full tutorial calibrations,
large model builds and long evolutions require a separate request. Review the
final tree for `.expr`, `Sym((`, duplicated algebra, accidental densification,
stale schema checks and unqualified imports. No release with silent changes to
units, reference basis, cached product semantics or historical results.

## Evidence so far

### Verified against SQT ce42b83

All **471 checks passed** in the focused SQT run with QuantumToolbox 0.50.0.
The run included [operator inspection](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/test/quantum/canonical/operator_inspection.jl),
[selection](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/test/quantum/canonical/selection.jl),
[compilation](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/test/quantum/canonical/compilation.jl)
and the [optional QuantumToolbox suite](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/test/quantum/canonical/compilation_quantumtoolbox.jl).
These cover property and identity inspection, explicit adjoints, guarded
zeros, sparse complete products, tensor order, native dimensions and
near-threshold Hermiticity cleanup. The projected charge test compares
`QobjEvo` and the callable plan with a supplied square distinct from the
square of the projected charge.

A separate two-resonator check reproduced both six-dimensional matrices
from explicit Kronecker products for two distinct owner pairs. The reloaded
procedure required the explicit algebra binding described above. The original
Hamiltonian remained unchanged.

Both `compile` and reconstructed `compiled_terms` returned the expected
off-diagonal entries $2\pm3i$ for real inputs 2 and 3. A shifted charge
square with $n_g=1/4$, projected $N=\operatorname{diag}(0,1)$ and an
independently supplied $N^2=\operatorname{diag}(1,3)$ gave
$\operatorname{diag}(17/16,41/16)$.

The [sparse allocation benchmark](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0/benchmark/compiled_sparse.jl)
measured zero allocated bytes for warmed `evaluate!` calls at dimensions
100, 400 and 1000, with `herm_check` set to 0 and to `1e-8`. Compiling the
plan allocated 8.44 to 9.11 MB across the six cases. These figures apply to
the benchmark's fixed-bandwidth matrices and preallocated destination. They
do not establish the cost of a QuantumDevices gate callback.

### QuantumDevices checks on Julia 1.13.2

The integrated model, recipe, control and display run passed 2,770 checks.
The separate persistence run passed 819 checks. Focused regressions also
exercise multi-owner identities and zeros, held adjoints, scalar expression
round trips and display grouping. The package precompiled with the
QuantumToolbox extension loaded. The examples in the symbolic Hamiltonian
and component guides ran in the documentation environment.

A second cross-version check used a five-state transmon written in a separate
Julia process with the pre-conversion backend. With `EC = 0.25`, `EJ = 18`
and `ng = 0.125`, the imported expression matched the charge-basis matrix
before and after saving to schema 7.

The mixed recipe example gave first-transition frequencies of 4.99230
and 4.99215 GHz when applying the exchange approximation before and after
selection, respectively. Both used the same symbolic formula. The latter
matrix matched the independent projection into the full model's three
lowest eigenstates. The default 101-state transmon gave 5.73823 and
5.45897 GHz for its two lowest transitions at `EC = 0.25` and `EJ = 18`.

In a fresh Julia process, a stored two-state model replayed its upstream
two-step `parameterize` declaration. The ordered definitions, environment
and effective matrix matched, and cached gate compilation succeeded.

### Remaining QuantumDevices checks

Check solver integration, clean downstream installation and memory behavior
as the numerical compiler changes. Repeat the mixed recipe, matrix, replay
and bundle tests with that compiler.
