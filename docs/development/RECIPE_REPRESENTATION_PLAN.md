# Component declarations, symbolic recipes and reusable projections

**Implementation status and remaining design.** This extends the
[ordered recipe plan](RECIPE_IMPLEMENTATION_PLAN.md). The implemented subset now
includes function-style `@model_recipe` declarations with named branches, explicit
returns, local and joint selections, `PreparedRecipe` materialization, projection
`free`/`at` metadata and in-memory `BakedRecipe` evaluation with captured reference
frames and reusable SQT numerical coefficient evaluators. Existing component
construction dimensions can be supplied through
`numerical`; symbolic work must precede numerical boundaries. Gate capture and
schema-7 persistence preserve the resulting concrete recipe trees and metadata.

The broader design below still proposes `@component`, new operator
representations, persistent projection edge maps, lazy recovery of unseen
operator products, and the corresponding
schema-8 migration and full dependency-based cache invalidation. The
[current macro guide](../src/user_guide/recipes_with_macros.md) demonstrates the
supported subset. The [project guide](PROJECT_GUIDE.md) describes the surrounding
contracts; extend them alongside implementation and migration tests.

The target workflow is to choose a basis once at a coupler bias, sweep flux without
repeating that projection, then add a drive whose operator product was unknown at build
time. The same recipe interface should support a symbolic approximation before the first
matrix is generated. Success requires both the right spectrum and the right matrix
elements in the captured coordinates.

## Pre-implementation architecture audit

The original audit covered QuantumDevices `c69e95b` and SymbolicQuantumTheory
(SQT) `09c1a76`. The dependency update moves the project to SQT `5229fc0`
for the numerical API below. This table records the architecture before the
implemented subset above; it is retained to explain the remaining design work.
Paths in the tables are relative to [src](../../src/) or [test](../../test/) as indicated.

| Boundary | Current flow and evidence | Implication |
|---|---|---|
| Declarations | [Component](../../src/Components/Component.jl) validates matching variable/default and operator/generator maps, atomic owner references, dimension and Hamiltonian. [Tunable transmon](../../src/Components/constructors/flux_tunable_transmon.jl) keeps normalized flux inside the effective Josephson energy. | Generate existing constructors. Preserve physical scalar identities and the full nonlinear coefficient. |
| Recipe capture | [Macro](../../src/recipes/macro.jl) generates ordinary factories. It accepts simple arguments, one selection per retain and only an initial combine. A first multi-component single selection wraps a default composition. [Construction](../../src/recipes/construction.jl) orders explicit aliases before uncovered components. [Snapshots](../../src/recipes/snapshots.jl) copy scopes and validate ownership. | Multiple independent branches must survive until combine. A first multi-axis retain cannot silently create a full tensor model. |
| Symbolic work | [Procedure capture](../../src/recipes/procedures.jl) stores YAML and data bindings. [Derivation](../../src/model/derivation.jl) sums child formulas and interactions before invoking the procedure. Same-basis validation rejects new atoms. Analysis permits changes but cannot build. | Defer numerical validation of intermediate formulas until realization. Preserve analysis-only behavior. A representation change needs an explicit operator map. |
| Preparation | [Preparation](../../src/model/preparation.jl) demands dimensions and lowers terms recursively, including symbolic intermediates. [Stage classification](../../src/recipes/inputs.jl) infers operations from shape. [Graph](../../src/recipes/graph.jl) shares those heuristics. | A cosine can be legal upstream and disappear before realization. A symbolic pair of 101-state systems must not trip a numerical tensor cap before conversion to small boson spaces. |
| Coordinates | [Frame construction](../../src/model/symbolic_stages.jl) creates raw leaf matrices. Composite inputs are solved and rotated even for an all-state selection. [Selection](../../src/model/projection.jl) resolves labels through tracking and stably sorts pure reductions by energy. | A symbolic join must avoid implicit solves. Store the actual ordered columns of each numerical change of basis, including full rotations. |
| Assembly | [Construction](../../src/model/construction.jl) adds interactions to a diagonal spectrum sum on ordinary composites. [Tracking](../../src/utils/tracking/dressed_states/dressed_states.jl) inherits pure reductions and can assume diagonal initial data when interaction vanishes. | Those shortcuts can give incorrect off-diagonal elements, energies and labels at a changed flux in a fixed basis. |
| Values | [Resolver](../../src/recipes/parameter_resolution.jl) reconciles defaults, shared atomic keys, scoped overrides and gate values. [Model compilation](../../src/model/numerical.jl) already accepts fixed-basis free coefficients. | Separate projector reference values from evaluated values. Preserve the existing fixed-final-basis compiler and gate pulse paths. |
| Products | [Projection](../../src/model/projection.jl) propagates required words down, multiplies at leaves and tensors projected factors. [ResolvedRecipe](../../src/recipes/ResolvedRecipe.jl) keeps assignments and children but loses the isometries. [NumericalModel](../../src/model/NumericalModel.jl) aliases those maps. | Keep eager products and persist edge maps. Resolve later misses from captured data alone. |
| Gates and storage | [Gate build](../../src/gates/recipes/construction.jl) collects extra terms up front. [Reuse](../../src/gates/recipes/reuse.jl) checks compatibility and compilation rejects misses. [Assignment validation](../../src/io/device/recipe_assignments.jl) requires complete Hamiltonian words. [Writer](../../src/io/device/storage.jl) emits schema 7. | Permit new products after compatibility checks. Preserve old bundles with incomplete reconstruction data. |

SQT's `src/core/algebra/algebras.jl` and `src/quantum/procedures/procedures.jl`
motivate declaration sections and ordered steps. Its stored procedure loader includes
`substitute` and `power_series`. It does not list `schrieffer_wolff` as an implicit
builtin. The [pinned SW guide](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/5229fc0b0422605c2f4c9ba266fb7e37d1d8626e/docs/src/schrieffer_wolff.md)
describes a structured result. QuantumDevices expects an expression plus history
and rejects arbitrary executable bindings. SQT should expose a storable
procedure returning the effective Hamiltonian and history before we claim
portable SW support. QuantumDevices needs no SW-specific dispatch.

### SQT owns the procedure language

Both of these forms work today. The following declaration example needs
no matrix construction.

```julia
using QuantumDevices
import SymbolicQuantumTheory as SQT

SQT.@procedure expand_mode(m) begin
    @step expand
end

@model_recipe reusable(q) begin
    @step symbolic expand_mode
    @step retain 0:2
end

@model_recipe inline_mode(q) begin
    @step symbolic (SQT.@procedure (m,) begin
        @step expand
    end)
    @step retain 0:2
end
```

Keep the symbolic argument as one Julia expression. SQT parses its own
inner steps. The outer macro evaluates the procedure expression once per
factory call and forwards the result to the ordinary Recipe constructor.
Preserve explicit systems and data bindings. Only derive, build and explicit
replay execute the captured transformations.

The compatibility contract is a procedure SQT can store and reload, its
data bindings, and an expression with history that QuantumDevices can
capture. SQT owns the operation vocabulary, argument syntax, evaluation
and interpretation of algorithm-specific results. QuantumDevices owns
physical identities, stage order, representation assignments and validation
at the numerical boundary. Adding an SQT step within this contract requires
no QuantumDevices parser, operation list, wrapper or dedicated storage tag.

Two remaining dependencies deserve tests. First, `derivation_record` currently
walks SQT history fields and `procedure_history_value` handles a finite set
of data types. Prefer a versioned data-only history export from SQT for new
payloads. Keep legacy history readers and reject unsupported payloads with
the recipe path. Second, the expected revision in `procedure_environment()`
had drifted from the project pin before this update. Check that they agree
and distinguish the expected revision from the actual loaded source when
using a development checkout. Keep old producer records readable.

## Proposed user contract

The following snippets illustrate future syntax. Only the enclosing macros are public.
Use ordinary Julia expressions for selections and coefficients. Examples use existing
string-keyed component access to avoid collisions with component fields.

```julia
@component Oscillator begin
    @parameters begin
        ω
        K = -0.2
    end
    @operators begin
        a = QT.destroy
        n = QT.num
    end
    @dimension 8
    @hamiltonian begin
        harmonic = ω * n
        harmonic + K / 2 * a' * a' * a * a
    end
end

@model_recipe pair(q, c; bias=0.25) begin
    flux = c.variables["flux"]
    left = retain(q, 0:3)
    center = retain(c, 0:5; parameters=Dict(flux=>bias), free=(flux,))
    link = Interaction(:link, 0.04 * q.operators["charge"] * c.operators["charge"])
    system = combine(left, center; interactions=[link])
    return retain(system, 0:1, 0:0; free=(flux,))
end

r = pair(q, c)                  # PreparedRecipe
gate = GateRecipe(r)
baked = bake(device, r)         # BakedRecipe
shifted = build(baked; parameters=Dict(c.variables["flux"]=>0.26))
```

Here both inputs are charge-basis transmons and the second is tunable.
The first selection gives 4 × 6 states. The last selects two dressed labels
for spectroscopy. Keep more states for leakage-sensitive evolution. Frequencies
are in E/h, flux in Φext/Φ₀. The reference bias supplies the default
evaluation point. Specify `at=(flux=>bias,)` on a retain call when the
projector needs a separate reference. Omit the last `free` keyword to
reselect the dressed states at each sweep point.

### Build a hierarchy in one recipe

Make the common case read from top to bottom. A qubit, tunable coupler
and second qubit each start in their own large charge basis. Reduce the
three local bases before constructing any tensor product. The following
syntax is proposed. The [current macro guide](../src/user_guide/recipes_with_macros.md)
describes the interface available today.

```julia
@model_recipe processor(q1, c, q2) begin
    left = retain(q1, 0:2)
    center = retain(c, 0:3)
    right = retain(q2, 0:2)
    system = combine(left, center, right; interactions=:auto)
    return retain(system, 0:7)
end
```

| Result | Input | Size at build |
|---|---|---|
| `left`, `center`, `right` | Independent q1, c and q2 Hamiltonians | 3, 4 and 3 |
| `system` | The three retained subsystems in argument order, with registered links | 36 |
| Returned recipe | The lowest eight eigenstates of `system` | 8 |

Replacing the final line with `return retain(system, 0:1, 0:0, 0:1)`
selects the four dressed qubit occupations with the coupler in its ground
occupation. These can differ from the four lowest energy ranks. Use enough
states for leakage when simulating a gate.

Today the same **eight-state** calculation can be written in a single
factory with local constructors. This example assumes registered components
and couplings. It is the numerical regression fixture for the short form.

```julia
@model_recipe processor_current(q1, c, q2) begin
    left = Recipe(device, [q1]; states=Dict(q1=>0:2))
    center = Recipe(device, [c]; states=Dict(c=>0:3))
    right = Recipe(device, [q2]; states=Dict(q2=>0:2))
    inputs = (; left, center, right)
    @step combine inputs=inputs interactions=:auto
    @step retain 0:7
end

recipe = processor_current(device, q1, c, q2)
graph(device, recipe)
model = build(device, recipe)
```

#### Reduce a group before joining the rest

Name a subsystem when its output feeds a later calculation. Only the
arguments to each call enter it. Here `right` first enters at the second
combine. No extra block, input list or separate factory is needed.

```julia
@model_recipe staged_processor(q1, c, q2) begin
    flux = c.variables["flux"]
    left = retain(q1, 0:2)
    center = retain(c, 0:3; free=(flux,))
    right = retain(q2, 0:2)

    pair = combine(left, center; interactions=:auto)
    reduced_pair = retain(pair, 0:5; free=(flux,))

    system = combine(reduced_pair, right; interactions=:auto)
    return retain(system, 0:7)
end
```

The pair has 12 states before reduction and six after. The outer join
combines the six pair states with three untouched q2 levels, giving 18
states before the final eight. This is a different approximation from
the 36-state calculation. Validate it against the equivalent nested tree,
then increase the pair cutoff to check convergence. With all 12 pair states
retained the spectra should agree with the flat model. Compare subspaces
or observables when eigenvectors differ by phases or degenerate rotations.

**Check against the existing API.** The constructor equivalents were run
at `42bfbc2` using nine charge states per input, (EC, EJ) values of
(0.25, 18) and (0.27, 19) GHz, a zero-flux coupler with (EC, EJmax)
of (0.30, 32) GHz and two 0.01 GHz charge–charge links. Graph inspection
confirmed the 36-state joint model and the 18-state alternative. Both
produced eight states. The full 12-state pair agreed with the flat spectrum
under Julia's default approximate comparison. Six pair states shifted the
largest absolute energy difference among the eight to about 2.76 × 10⁻⁵ GHz.
This small fixture checks construction order only. It establishes no
convergence threshold for a physical device.

Only q1–c coupling belongs to the pair. Links from either member to q2
enter at the outer join. For a flux sweep, the local coupler and pair
projectors are fixed. The final eight-state projection is adaptive. Use
`return retain(system, 0:7; free=(flux,))` to freeze it too.

#### How to read and capture a recipe

1. Every operation takes an explicit source and returns a new declaration.
   A local assignment names the result. Reassigning a local changes what
   subsequent lines see. Earlier results keep their inputs. Physical roles
   in the header stay available for expressions such as `c.variables["flux"]`.
2. `combine` uses its positional arguments in tensor order. Check disjoint
   physical owners at each join. For example, `combine(pair, left)` would
   count q1 twice. Explicit interactions must span the supplied inputs.
   `:auto` selects only registered links crossing the current join.
3. One final `return` identifies the root. Traverse dependencies from that
   result. Reject a missing result, a scalar result or disconnected stages
   with the assignment name and line. Never include an unused component
   automatically. Preserve alias paths in `graph`, including the stages
   that own the links, free keys and dimensions.
4. Use ordinary Julia calls inside the macro. Bind the four operation
   names locally to private constructors. Keep user helpers, keyword values,
   physical expressions and nested SQT procedure syntax in their own scopes.
   Evaluate arguments once per invocation. Store the resulting declarations
   and data bindings. Never evaluate saved Julia source on load.
5. Keep the current ordered `@step` form and direct constructors as documented
   entry points. Choose the grammar per recipe body. Reject mixed outer
   styles with a diagnostic. Inner `@step` lines in an SQT procedure always
   belong to SQT. Both forms share the same physical and stage validation.

### PreparedRecipe and BakedRecipe

Calling a generic recipe with components returns a `PreparedRecipe`. It
captures the declaration, named role assignments and evaluated arguments
including defaults. For example, `r.inputs.c` identifies the coupler.
`GateRecipe(r)` retains those inputs together with the declaration. No
generator, eigensolve or projection runs when assigning the roles.

Resolve device lookups such as `interactions=:auto` at device capture.
Keep the existing device-first factory call available for compatibility.
Both paths lower to the same concrete Recipe tree. Preserve that tree and
its input mapping in captured gates independently of later definition edits.

`build(device, r)` returns a NumericalModel directly. For repeated evaluations,
`bake(device, r)` resolves device inputs and executes the reference construction
once. Its BakedRecipe owns the reusable symbolic and numerical data for each
branch. Each `build(baked; parameters=...)` returns a NumericalModel for one
operating point. The gate definition keeps the PreparedRecipe. Bake data is
optional execution state, independent of the gate's saved calibration.

Index baked stages by ordered occurrence path through the captured recipe.
Index each free scalar identity back to the affected paths. Shared variables
may appear in multiple branches and several variables may affect the same
branch. Store one record per occurrence, avoiding a copy per variable or
combination of overrides. For each record keep the following data.

| Data | Purpose during a build |
|---|---|
| Child links, physical identities, reference values, local free set and dependencies of coefficients and basis choices | Mark affected paths from all changed identities, then visit each once from leaves to root. |
| Effective formula, history, representation assignments and ordered words | Retain symbolic coefficients for reevaluation and the maps needed for later products. |
| Resolved stage, original operators, projectors, tracking data and complete products | Share reference storage by identity. Reuse fixed coordinates and reconstruct missing words. |
| Fixed contributions and reusable evaluators for parameter-dependent terms | Reevaluate in the same frame or recreate the evaluator when an input frame changes. |

For example, when only coupler flux varies, both qubit branches remain
untouched. With a free local coupler projection, reevaluate its reduced
Hamiltonian. A subsequent adaptive dressed selection must be solved again.
If that selection also fixes flux, use its stored columns and evaluate the
final matrix directly when no intermediate states are requested. Changes in
two branches invalidate their common parent only once. Keep a fresh build
available for changing inputs outside the union of declared free identities.

### SQT numerical conversion

The [new numerical API](https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl/blob/5229fc0b0422605c2f4c9ba266fb7e37d1d8626e/src/quantum/formalisms/canonical/compilation/numeric.jl)
separates one-shot `SQT.to_numeric(H, assignments, values)` from reusable
`f = SQT.prepare_numeric(H, assignments, values)`. Its NumericalEvaluator
snapshots explicit bindings and fixes the layout. `f()` uses the defaults
and `f(overrides)` changes values for one call. Retire `return_constructor`
in integration examples. No existing QuantumDevices source or test calls
use that keyword. Check the actual loaded revision in integration tests.

Use SQT evaluators where the layout and operator assignments are compatible.
Pass tensor spaces in recipe order, supply all resolved static values and
check dimensions, E/h units, cleanup and backend types. Validate the entire
override dictionary in QuantumDevices before dispatch. SQT ignores unrelated
keys. Reject unknown and non-free inputs, then route only relevant atomic
keys to each evaluator. A changed assignment or basis requires a new evaluator.

After projection, use one neutral atom per distinct complete word in the
reduced space, bound to its cached projected matrix. Never feed separately
projected factors to SQT for multiplication. Where the layout, symbolic
domain or scalar operations prevent reusable conversion, use the existing
QuantumDevices complete-word compiler for supported expressions. Otherwise
report the stage and unsupported operation. Keep gate callbacks on the
existing control and time-dependence contract.

### One selection command

| Proposed call | Selection |
|---|---|
| `retain(q, 0:2)` | The lowest three energy eigenstates of q. |
| `left, right = retain((q1, q2), 0:2, 0:3)` | Two independent local selections. Return a tuple of declarations without a tensor product. Equivalent to two individual calls. |
| `retain(system, 0:5)` | Six joint energy eigenstates of the supplied system. |
| `retain(system, 0:1, 0:2)` | Cartesian product of dressed occupations on a two-component system. |
| `retain(system, [(0,0), (1,1)])` | Two specific dressed labels. |

The first argument distinguishes a tuple of independent sources from one
joint result. A tuple needs one selection per input. For a joint result,
check ranges against flattened physical component order. Enumerate the last
axis fastest. Check uniqueness, nonnegative integer types and size before
Cartesian expansion. Check label coverage at solve time and require tracking
for occupation labels. Preserve the stable energy order for pure reductions
and record the request-to-column permutation. The existing single-selection
`@step retain` keeps its current default composition on multiple inputs.

### Representation and expression rules

A symbolic branch accepts SQT procedures. Combining symbolic branches sums
expressions and interactions. An explicit numerical step, a retain, or a join
with a numerical branch realizes the necessary symbolic inputs. A terminal
symbolic recipe remains available to `derive`. Calling `build` supplies an
implicit terminal realization for executable recipes. An untouched component
uses its captured dimension and generators. Preserve the existing ordinary
numerical composition and dressing path when building a plain join.

Reject SQT procedures downstream of realization, including a procedure on
a node whose own input selections have already projected it. Validate each
path separately, including named inputs and direct constructors. Allow a
symbolic sibling to finish its own work before joining. A change of representation
must declare numerical assignments for the surviving atoms.

After realization allow sums, differences, products, adjoints, nonnegative
integer powers and scalar functions. Interpret operator multiplication as
an ordered physical word. [Current term extraction](../../src/symbolics/terms.jl)
calls `SQT.expand`. Require a structural lowering path after realization that
distributes products, reverses adjointed words and preserves factor order without
invoking algebraic identities, substitution, normal ordering or simplification.
Use neutral physical atoms at this boundary. Multiplying returned matrices
directly remains ordinary reduced-space multiplication.

## Basis and parameter contract

Keep the recipe tree as the only persisted definition. Add a small immutable
`StageSpec` to `CompositeRecipe` with operation, representation assignments,
projection reference pairs and free identities. Normalize old shapes through
the existing stage classifier. Derive branch state from the tree. Never store
a second mutable state flag on a shared component.

Keep `BuildNode` transient. Add an optional ordered tuple of edge records to
`ResolvedRecipe`. Each record associates an input alias with the actual isometry
P (parent-space rows from the input, retained columns), selected indices, labels,
reference parameters and allowed free identities. Distinguish an identity edge,
a numerical representation root and a historical edge with unavailable data.
Store each tensor factor separately. A representation root owns its actual
generator matrices, even when its symbolic ancestry has no numerical assignments.

### Fixed-reference evaluation

1. `build(device, recipe; parameters)` remains a fresh build.
   `bake(device, recipe; parameters)` captures the reference and reusable frames once.
   Use existing override precedence for evaluated values. An explicit `at`
   overrides only projector construction for its selected keys, even on a fresh
   build. Require those keys in the adjacent free set. For a fully adaptive
   comparison omit both annotations. Never mutate device defaults.
2. Bind `free=(flux,)` on the retain call that owns the projection.
   Accept multiple physical identities in the tuple. Partition by branch dependency, applying a shared
   identity on each affected input. Reject duplicates, unrelated identities,
   unknown or missing values and parameters eliminated by the effective formula.
   References on separate edges may differ. Resolve each reference subtree
   independently and record both the projector point and the evaluation point.
3. Baked evaluation overlays finite physical values on the captured operating
   point. Compare against the original capture on every call. Reuse unaffected
   subtrees. A changed dependency can cross a fixed projection only when listed
   there and its input coordinates are unchanged. Recompute other affected
   selections and all dependent frames. If an upstream basis moved, invalidate
   a downstream frozen edge even when dimensions match. Rebuild that edge at
   the new point and report the invalidation in the resolved record. Reject contradictory
   explicit pins with a path diagnostic. Permit correction by freezing the same
   dependency upstream. Include generator, operator-map and transformation
   dependencies. Reject free variation of a basis-defining transformation
   unless its reference is explicitly fixed.
4. For fixed columns assemble the evaluated Hamiltonian from complete projected
   words. For the existing split-junction model with flux alone varying, check
   H(φ) = D₀ − [EJ(φ) − EJ(φ₀)] P† jump P / 2 in the local reference eigenbasis.
   Use the full nonlinear EJ. At changed values solve the reduced Hamiltonian
   when states are needed. Keep its coordinates fixed. Reuse inherited energies
   only when the reference is unchanged.
5. A numerical join can rotate **within** retained spaces. Record that rotation
   separately or compose it into the edge map. For fixed downstream projections
   keep the captured input frame and assemble the full uncoupled matrix there.
   Seed dressing with the actual uncoupled eigenvectors, or track from the
   captured eigensystem to the evaluated one in the same coordinates. Preserve
   diagnostics and disable diagonal shortcuts when their assumptions fail.
   Never reinterpret reference labels as instantaneous energy ranks.
6. `make_hamiltonian(model, free_parameters)` continues to hold the entire
   final basis fixed. It does no adaptive reselection. Pulse path controls
   remain distinct from recipe free identities. Resolve voltage-to-flux maps
   and relative offsets once. A sweep can change coordinates between samples.
   Evolution uses one prepared frame throughout.

### On-demand products

For a requested word W, check the stage cache first. At a numerical root,
multiply its original factors in order. At a projection, resolve W upstream
and form P† W P. At a join, split by physical owner without reordering
within each input, recurse, project and tensor in alias order. Empty factors
give identities of retained size. Include adjoint flags. In particular
P† A B P and (P† A P)(P† B P) differ in general.

A cache belongs to one coordinate frame. Keep required Hamiltonian words
eager. Preflight additional words before compiling callbacks. Synchronize
cache reads and insertions per frame, compute recursively outside the lock
and publish complete results only. Give concurrent compilers stable snapshots
of requested entries. Keep locks outside recipe identity and storage.
Preserve public map aliases. Direct mutation of matrices invalidates reuse
and requires rebuilding. Never run a generator, diagonalization, procedure
or device lookup to satisfy a miss. Missing historical data must give a
targeted rebuild error.

## Implementation map and function contracts

Signatures below are proposed Julia interfaces. Paths are relative to `src/`.
Rows name the caller and observable effect. Helpers are internal and pure
unless the row specifies capture, execution or mutation. Retain existing
optional arguments on extended methods.

### 1. Definition, macro and capture

| File and signature | Caller, result and checks |
|---|---|
| `Components/macro.jl` (new) · `macro component(name, body)` | Expand sections into a hygienic named constructor with required/default physical keywords, dimension, subscript, label and metadata. Reject duplicate names, missing Hamiltonian and collisions with local identity I. Bind I to the owner identity. Call existing parameter, operator and Component constructors once per invocation. No generated global registry. |
| `recipes/stages.jl` (new) · `stage_spec(operation; representations=(), at=(), free=())` | Direct Recipe constructors and macro lowering return a normalized StageSpec. Validate keyword placement, identity uniqueness and immutable copies. Thread through `construction.jl` finish_recipe and inherited_recipe. Add equivalent Recipe keywords `operation`, `representations`, `at`, `free`. |
| `recipes/stages.jl` · `stage_state(definition, children; path=())` | Capture, graph, derive and preparation return operation, ordered owners and symbolic/numerical state. Validate after names resolve, before running any user code. Report offending path and first numerical boundary. Preserve legacy Leaf and Combine handling. |
| `recipes/macro.jl` · `recipe_factory_signature(header)`, `recipe_factory_body(body, device, components)` | Generate component-only and compatible device-first calls. Select legacy step lowering or the explicit return form. Preserve anonymous factories, line numbers, local scope and once-only evaluation. Protect header roles and local operation names. |
| `recipes/PreparedRecipe.jl` (new) · `PreparedRecipe(definition, inputs::NamedTuple, arguments::NamedTuple)`, `materialize_recipe(device, r::PreparedRecipe)` | Factory calls capture validated roles and options. Device-aware callers resolve names and return an ordinary Recipe tree without numerical work. Extend build, derive, graph, bake and GateRecipe to accept the wrapper. Preserve role mappings across gate capture, detach and save/load. Test the same declaration with two distinct sets of components and independent calibration captures. |
| `recipes/macro.jl` · `lower_recipe_body(body, components; path)` | Emit local constructor bindings and Julia assignments. Capture the final returned declaration and attach names for inspection. Preserve nested SQT macro expressions. Keep existing lower_recipe_step for legacy bodies. |
| `recipes/operations.jl` (new) · `retain(source, selection, more...; at=(), free=(), parameters=Dict(), kwargs...)` | Local call returns a projection declaration or a tuple of independent projections. Normalize selections with existing retained_states validation. Record free and at on the owning projection. |
| `recipes/operations.jl` · `combine(first, second, rest...; interactions=(), kwargs...)` | Local call returns a composite declaration with ordered input aliases. Reject overlapping ownership. Resolve registered interactions once at device capture. |
| `recipes/operations.jl` · `symbolic(source, procedure; kwargs...)` | Local call captures an SQT declaration for one symbolic input, including a joined system. Validate bindings and the numerical boundary without running the procedure. |
| `recipes/operations.jl` · `numerical(source; dimension=nothing, dimensions=nothing, representations=())` | Local call declares realization of one input or joint result. Accept one dimension for a single space or an ordered tuple for multiple spaces. Reject conflicting options. No matrices are built here. |
| `recipes/snapshots.jl`, `equivalence.jl`, `graph.jl`, `display.jl` · `copy_stage_spec(spec, old_scope, new_scope)`, `planned_stage_details(definition, sources; defer_solve=false)` | Snapshot and draft rebind scoped atoms, freeze data and include spec in structural comparison and hash. Graph reports realization, dimensions, references, free keys and unresolved inputs without executing anything. Exclude numerical caches from equality. |

### 2. Symbolic execution and realization

| File and signature | Caller, result and checks |
|---|---|
| `model/derivation.jl` · `derive_node(definition, children, components; path, systems=nothing)` | Shared inspection and build pass returns formula, history and active operator declarations. Carry outputs through consecutive procedures. Transform interactions into the same representation or reject unmapped references. Never rerun a procedure for graph, gate reuse or load. |
| `recipes/procedures.jl` · `capture_procedure(source; systems=(), bindings=(;), assumptions=(), mode=:same_basis)` | Extend with an explicit representation-changing mode. Store declarative output atoms and source-to-output maps in the stage spec. Preserve same-basis checks and analysis-only restrictions. Validate bindings against the pinned loader. |
| `model/representations.jl` (new) · `realize_operators(result, declarations, dimensions; path)` | Preparation maps surviving owner/atom identities to generator assignments and dimensions. First support one declared oscillator per owner with annihilation, adjoint, number and identity, e.g. `numerical(pair; dimensions=(8,8))`. Require explicit `representations=(... ,)` when ambiguous. Reject missing maps, invalid dimensions, residual operator functions and unresolved domains before generation. Validate generated QuantumToolbox dimensions and units. |
| `model/preparation.jl` · `prepare_captured_node(definition, components; enforce_limits=true, path="target")` | Consume a symbolic prefix as formulas, then create executable BuildNodes at numerical boundaries. Check tensor limits before allocation. Keep symbolic provenance without fake matrices. Defer expensive child solves to real selections, dressing or terminal output. |
| `symbolics/terms.jl` · `ordered_terms(expression::DeviceExpr)` | Numerical preparation, gate terms and I/O validation lower neutral expressions to coefficient/word pairs using the existing tuple convention. Reject unsupported operations and unresolved scalar domains. Audit all `terms` callers to avoid a hidden simplifying path. |
| `recipes/procedures.jl` · `run_procedure(spec, H::DeviceExpr, systems; path=())`, `derivation_record(result, spec, systems)` | Derive, build and explicit replay use SQT.load_procedure with captured data bindings. Return the expression and portable history through one shared path. Validate the result against its declared representation. Report incompatible declarations or history at the stage path. |

The following proposed integration fixture uses named SQT declarations,
a mapped interaction and a future SQT-storable SW procedure. The names stand for fixture
data. Each branch must carry its own owner through the substitutions.

```julia
@model_recipe oscillator(q) begin
    mode = symbolic(q, to_boson; mode=:representation, representations=boson_map(q))
    return symbolic(mode, expand_cosine)
end

@model_recipe dispersive_pair(q1, q2) begin
    left = oscillator(q1)
    right = oscillator(q2)
    pair = combine(left, right; interactions=[link])
    effective = symbolic(pair, dispersive_SW)
    model_space = numerical(effective; dimensions=(8, 8))
    return retain(model_space, 0:5)
end
```

Here `boson_map(q)` is a fixture helper returning declarative operator
images for that owner. Capture the returned data at factory invocation.
Lower `dimensions` to ordered assignments in StageSpec. Pass `dispersive_SW`
through the same `recipe_symbolic_procedure(procedure)` check as `expand_mode`.
The direct constructor must capture the identical spec. Preserve symbolic output systems
through `procedure_systems(spec, components, owners)` by adding an optional
`active_systems` keyword. Check subsequent procedures against those atoms.
One source operator can map to a sum of ordered words. Apply the recorded map
to incoming interactions before the symbolic join, including adjoints. Apply
the same mapping to later physical product requests at the representation root
before numerical projection. When a map is missing, identify the first
unavailable operator and its stage. Never substitute the original charge matrix
in a Fock space solely because its size matches.

The existing
charge model stores a jump operator. Supply its explicit phase/cosine mapping or
use a declared phase model for this fixture. Verify charge and coupling maps
together. Validate the effective formula against direct SQT before comparing
matrices. A change of frame also affects external observables. Require an explicit
transformed drive when no consistent map exists. Automatic time-dependent frame
corrections and arbitrary new mode counts are separate work.

### 3. Projection, baking and gate reuse

| File and signature | Caller, result and checks |
|---|---|
| `recipes/ResolvedRecipe.jl`, `model/symbolic_stages.jl` · `capture_edges(node, models, indices, projectors)` | Called by construction_frame and resolved_stage. Capture aliases, reference points, selected labels and actual P columns in order. Check input dimensions, orthonormality and tensor metadata. Extend all ResolvedRecipe constructors including stored and assignment attachment. |
| `model/projection.jl` · `operator_product(stage::ResolvedRecipe, word::Tuple)` | Shared recursion for eager and lazy evaluation returns a QuantumObject, memoizing complete words. Reuse local_product, leaf multiplication and projected tensor factors. Validate owner, atom, adjoint and frame. |
| `model/numerical.jl` · `products_for(stage, terms)` | Model and gate compilation obtain stable word maps before compile_hamiltonian. Populate missing words only after compatibility checks. Keep the static model.H copy path. |
| `model/parameters.jl` · `projection_values(node, resolution, path)` | Prepare and fresh build return branch reference/evaluation maps via resolve_recipe_inputs. Check at/free membership and finite real values without writing into recipe overrides. |
| `model/baked.jl` (new) · `bake(device::QuantumDevice, recipe::Union{PreparedRecipe,Recipe,Symbol}; parameters=Dict(), dressed_threads=nothing, tracking_threads=missing)` | Public constructor builds a BakedRecipe with captured declarations, reference model, dependency paths and reusable frames. Capture independently of subsequent registration edits. No optimization or evolution. |
| `model/baked.jl` · `bake_stage(node, resolved, children; path)` | Bake walks the captured tree once, returning a branch record with dependencies and evaluators. Check child ordering and preserve shared scalar identities. |
| `model/baked.jl` · `prepare_branch_evaluator(stage, words, values)` | Called at bake or when a frame changes. Return a fixed matrix, an SQT NumericalEvaluator or a complete-word evaluator. Validate numerical assignments before caching. |
| `model/baked.jl` · `affected_stages(baked, overrides)` | Build validates and normalizes the point, then returns affected paths in dependency order with no duplicates. Reject non-free overrides before evaluating any branch. |
| `model/baked.jl` · `build(baked::BakedRecipe; parameters=Dict(), dressed_threads=nothing, tracking_threads=missing)` | Return a fresh NumericalModel at the requested point. Never accumulate overrides across calls. Reuse stable products and immutable reference data, isolate mutable result arrays and changed frames. |
| `model/baked.jl` · `frame_action(edge, changed, input_frame)` | Baked traversal returns reuse, reassemble or rebuild from dependency identities, free set and input frame identity. Validate explicit anchors and propagate invalidation upwards. |
| `model/construction.jl` · `assemble_fixed(node, frame, values; dressed_threads, tracking_threads)` | Fresh at and baked paths compile full H and uncoupled H in the captured coordinates. Recompute eigensystems when needed. Preserve dimensions, reference shifts and ownership. |
| `utils/tracking/dressed_states/dressed_states.jl` · `fixed_eigensystem(reference, H; options, tracking_threads)` | Called by assemble_fixed. Return energy-ordered DressedStates using reference-to-target tracking in common coordinates, with degeneracy and overlap diagnostics. Honor disabled tracking. |
| `gates/recipes/reuse.jl`, `numerical.jl` · `_reuse_gate_data(model, gate)`, `_compile_gate(model, gate, extra, values; kwargs...)` | Compare captured stage specs, actual parameter contexts, controls and provenance first. Resolve gate words via products_for. Never rebuild a model on a cache miss. Leave path binding, duration, calibration snapshots and the single evolution 2π conversion unchanged. |

### 4. Persistence and registration

- Register new files explicitly in `Components/Components.jl`, `recipes/recipes.jl`
  and `model/model.jl`. Define StageSpec before CompositeRecipe and edge
  data before ResolvedRecipe. Load baked methods after construction.
  Register `PreparedRecipe.jl` and `operations.jl` before macro expansion helpers. Export
  `@component`, `PreparedRecipe`, `bake` and `BakedRecipe` in
  `QuantumDevices.jl`.
- Update `io/device/storage.jl` and `manifest.jl` for proposed schema 8.
  In `recipes.jl` and `procedures.jl`, encode operation, bindings, free
  identities and maps as validated data with existing generator codecs.
  In `domain.jl` and `recipe_assignments.jl`, add
  `restore_edges(records, inputs, operators; path)` returning validated
  maps. Check aliases, dimensions, finite entries, isometry tolerance,
  selection cardinality, owner coverage and identity mapping. Reject
  malformed fields before use. Recreate locks locally. Persist required
  products, omit incidental lazy entries and preserve assignment aliases.
- Extend `io/device/validation.jl` to check that H, products and states share
  coordinates. Add `upgrade_stage_fields(fields, schema; path)` in
  `io/device/recipes.jl` for the read path. Schemas 1–7 keep their existing
  migrations and trust rules. With no stored edge metadata, use cached words
  only. Do not infer P from spectra. BakedRecipe is in-memory execution state.
  Persist recipe and built model separately. Recreate evaluators by baking a
  restored definition.
- Legacy data with SQT after projection remains readable for passive inspection
  and use of captured matrices. Mark incompatible paths during migration.
  Reject fresh execution of those paths with a diagnostic. Move a procedure
  earlier only when the author intends it to determine the basis. For a
  reference-basis perturbation, construct physical expressions or vary
  coefficients in that basis. Never reorder an approximation automatically.

## Delivery order and acceptance

Each change includes its own storage and passive inspection coverage when
it adds persisted fields. Coordinate a single schema release across the work.

| Order | Deliverable | Tests and observable acceptance |
|---|---|---|
| 1 | Characterize current behavior and add stage classification | Extend `test/recipes/{macro,procedures,snapshots}.jl` and `test/model/symbolic_stages.jl`. Exercise direct, macro, registered and drafted trees. Reject post-numerical procedures before any side effects. Keep valid symbolic siblings, analysis and passive graph/replay tests. |
| 2 | Retain edge maps and support late products | Extend `test/model/projection.jl` and `test/gates/recipes/model_reuse.jl`. Replace the missing-word rejection fixture for reconstructible models. For a three-state lowering operator cut to two, compare a a† against the full projection and verify it differs from multiplying reduced matrices. Test a nested mixed-owner word, repeated and concurrent misses, incompatible gates and historical rejection. Count generator and solve calls. |
| 3 | Separate symbolic preparation from numerical realization | New `test/model/representations.jl`. Count zero generators for derive and intermediate symbolic joins. Compare a mapped oscillator to direct formulas. Add the coupled SW fixture once SQT supports its stored form. Test unsupported maps, domain failures, mixed joins, terminal implicit realization and unchanged default numerical recipes. |
| 4 | Add fixed references and baked evaluation | New `test/model/baked.jl`. Compare small charge models at reference and shifted flux to explicit P† H(φ) P including off-diagonals. Check local-only versus double freezing, shared variables, changed-frame invalidation, repeated A/B/A points, tracking disabled and eigenpair residuals. Verify full-rank spectra against fresh builds. For finite truncation measure convergence with extra levels instead of requiring equality to adaptive spectra. |
| 5 | Expose declaration syntax | New `test/components/macro.jl` and extend `test/recipes/macro.jl`. Compare constructors, keyword hygiene, required/default variables, generator identity and no eager calls. Test local versus joint ranges, tuple lists, Cartesian order, disabled tracking, alias order, keyword collisions, overflow, malformed sections and duplicate interactions. |
| 6 | Cross-feature release checks | Extend `test/io/{procedures,objects,safety,gate_workflows}.jl` and gate runtime/reconciliation tests. Round-trip nested numerical models, request an unseen word after loading, check malformed maps and legacy fixtures. Confirm control baselines and nonlinear flux at pulse samples. Test no new work in callbacks. |

Deliver the flat retain/combine/retain syntax first. Compare its graph,
dimensions, energies, complete products and selected labels with the
current constructor fixture in `test/recipes/macro.jl` and
`test/model/composites.jl`. Then test named intermediate results. Test the 12 → 6 and
18 → 8 reductions, a full-pair cutoff, two independent groups, scoped SQT,
alias order, every coupling exactly once, no intermediate full tensor,
and passive inspection. Reject missing returns, mixed grammars, invalid
range counts, overlapping owners and disconnected stages. Test local reassignment,
tuple destructuring, nested calls and unchanged legacy step examples. Test saving
and loading the lowered tree without serializing executable macro syntax.

For baking, count branch evaluations for a single free flux, two independent
fluxes, a shared parameter and a joint nonlinear coefficient. Compare the
SQT reusable path with one-shot evaluation and explicit projected matrices.
Check unknown keys, immutable defaults, zero-change calls, fresh evaluation
after a basis change, lazy-product equivalence and concurrent reads. Verify
that no stored evaluator refers to a changed numerical assignment.

For procedure compatibility, exercise named, inline and factory-local
declarations through capture, derive, save/load and replay. Compare each
to its direct Recipe equivalent and direct SQT result. Include a stored
operation with no QuantumDevices implementation and verify that an unknown
binding fails passively. Never execute arbitrary functions while loading.

Register new files in `test/runtests.jl`. Before release update the
[project guide](PROJECT_GUIDE.md), [recipes](../src/user_guide/recipes.md),
[symbolics](../src/user_guide/symbolics.md), [projection](../src/explanations/projection.md),
[parameters](../src/user_guide/parameters.md), gate reuse and persistence guides,
extension examples and API reference. Replace projected-then-procedure
examples with explicit migration examples. Keep a small comparison of adaptive
and fixed flux sweeps. Run core, full test and normal docs commands from the
project guide during implementation. These release checks also cover the remaining
proposed features; their presence here does not establish completed validation.

Deferred work includes sampled multi-bias compression, arbitrary projector input,
additional selection commands, component dot aliases and a general-purpose
transformation framework. The first release uses existing dependencies and a
single retain command.
