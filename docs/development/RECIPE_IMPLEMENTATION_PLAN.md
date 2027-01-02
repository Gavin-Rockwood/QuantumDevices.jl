# Ordered symbolic and numerical recipes

## Decision

Give a physicist one way to specify the order of approximation, truncation
and composition. An SQT `@procedure` defines a calculation on a symbolic
Hamiltonian. A QuantumDevices `@model_recipe` defines a Julia function that
constructs a tree of ordinary recipes. Each resolved stage keeps its physical
Hamiltonian, parameter values, operator assignments, complete products and
input records. A symbolic stage also keeps its derivation.

~~~julia
@model_recipe low_levels(q) begin
    @step symbolic approximation
    @step retain 0:2
end

recipe = low_levels(device, q)
plan = graph(device, recipe)
formulas = derive(device, recipe)
model = build(device, recipe)
~~~

For a default charge-basis transmon, generate the operators in 101 charge
states, rewrite the formula, solve the rewritten Hamiltonian and retain
its three lowest eigenstates. Swapping the steps requests the original
three-state subspace. The [worked example](../src/user_guide/recipes.md#mix-symbolic-and-numerical-steps)
checks both orders with the same final formula.

## Architecture audit

| Existing boundary | Contract and consequence |
| --- | --- |
| [Declaration](../../src/recipes/construction.jl) and [capture](../../src/recipes/snapshots.jl) | The component form creates leaves with captured dimensions. Named inputs come first in tensor order. A selection belongs to an input edge. Copying a tree refreshes local scopes. Reuse these constructors so registration, drafts and parameter inventories keep working. |
| [Procedure capture](../../src/recipes/procedures.jl) and [derivation](../../src/model/derivation.jl) | A recipe stores the portable SQT declaration and explicitly bound data. At each node the procedure receives the sum of expanded child formulas and local interactions. Expand named coefficients back to physical variables for numerical use. `derive` exposes fresh history and ordered inputs without generating matrices. |
| [Preparation](../../src/model/preparation.jl) and [parameter resolution](../../src/model/parameters.jl) | Resolve dimensions, owners, guards, declarations and scalar values per occurrence. Build overrides take precedence. Analysis-only steps fail before numerical generation. Preserve every occurrence even when a solve can be skipped. |
| [Projection](../../src/model/projection.jl) and [assembly](../../src/model/construction.jl) | Ordinary assembly uses upstream eigenvectors to form each product basis. Applying that rule to every symbolic continuation used to rotate coordinates and solve intermediate Hamiltonians. Identify the stage that actually determines the basis before assembling the operators. |
| [Gate preparation](../../src/gates/recipes/construction.jl) and [reuse](../../src/gates/recipes/reuse.jl) | Collect drive products before projection. A cached model must match the recipe, bindings, parameter values and requested products. A gate contributes no energy to the reference eigensolve. |
| [Resolved recipes](../../src/recipes/ResolvedRecipe.jl) and [persistence](../../src/io/device/recipe_assignments.jl) | Operator matrices belong to the resolved stage. Model properties refer to the same data. Save the declaration tree and results. Reopening a bundle requires no factory definition, source evaluation or procedure execution. |

## Implementation order and contracts

### 1. Lower the notation to constructors

Include [macro.jl](../../src/recipes/macro.jl) from `src/recipes/recipes.jl`
after construction and export `@model_recipe` from `src/QuantumDevices.jl`.
Only the outer macro is public. A named header defines
`low_levels(device, q)`. An anonymous header `(q,)` yields the equivalent
callable. Local expressions execute once per invocation. The device and
components are ordinary arguments, so a branch can call another factory.
Capture the result in the existing definition format.

| Input to the factory | Constructor for that step |
| --- | --- |
| First `symbolic p` | `Recipe(device, [q], p; kwargs...)` |
| Later `symbolic p` | `Recipe(current, p; kwargs...)` |
| First `retain s` on one component | `Recipe(device, [q]; states=Dict(q => s), kwargs...)` |
| First `retain s` on multiple components | Build the default declaration for all the components, then select its joint output with `Recipe(current; states=s, kwargs...)`. |
| Later `retain s` | `Recipe(current; states=s, kwargs...)` |
| First `combine` | `Recipe(device, [q, r]; inputs=branches, interactions=terms, kwargs...)` with optional named branches and terms |

| Function in `src/recipes/macro.jl` | Caller, result and validation |
| --- | --- |
| `@model_recipe(header, body)` | The Julia parser supplies syntax. Return a named function definition or anonymous function. Qualify package operations and generate private temporaries. Never evaluate a caller expression during expansion. |
| `recipe_factory_signature(header)` | The macro obtains the optional name and ordered component symbols. Reject empty lists, nonidentifiers, duplicate names and the reserved device argument. |
| `recipe_factory_body(body, device, components)` | Build a block of constructor calls that returns the last recipe. Preserve source lines. Require at least one step. |
| `recipe_assignment(entry)` | Recognize local bindings and tuple destructuring. Validate targets before including the expression in the generated function. |
| `recipe_step_parts(entry)`, `recipe_step_keywords(arguments, kind)` | Parse each step into its kind, operands and ordered keyword expressions. Reject unknown operations, wrong arity, duplicates, splats and conflicting `states` or `procedure` options. |
| `lower_recipe_step(kind, positional, keywords, current, device, components, is_first)` | Choose a constructor from the table. Enforce stage-specific options and prohibit a later combine that would discard the accumulated recipe. |
| `recipe_factory_call(arguments, keywords)` | Emit the qualified Julia call. The ordinary constructor validates runtime owners, dimension limits, system arity, external bindings and state requests. |
| `recipe_symbolic_procedure(procedure)` | Called in the generated function. Accept the evaluated SQT procedure and pass it through unchanged. Reject a missing procedure or another value that could accidentally invoke a numerical constructor. |

### 2. Plan the basis once

In [inputs.jl](../../src/recipes/inputs.jl),
`symbolic_continuation(definition)` reports whether a symbolic recipe has
one input, no selection and no new interaction. Both the graph and assembly
use that decision. A single unselected component contributes its original
generator coordinates. A retained input contributes the coordinates of
the selected eigenvectors. A combination contributes an ordered product
basis. An explicit selection of **every** state still requests eigenvectors.

In [graph.jl](../../src/recipes/graph.jl),
`describe_graph(device, source, path=(); active, defer_solve=false)`
propagates deferred work to the appropriate child. It returns a graph node
with ordered edges and dimensions. `planned_stage_details(definition,
sources; defer_solve=false)` describes the basis operation and solve at
that occurrence. Preserve unresolved references and cycle diagnostics.
Neither routine executes an SQT step or operator generator.

### 3. Build numerical stages

Include [symbolic_stages.jl](../../src/model/symbolic_stages.jl) from
`src/model/model.jl` between numerical conversion and construction.

| Function | Callers, inputs, outputs and side effects |
| --- | --- |
| `construction_frame(node; dressed_threads=nothing, tracking_threads=missing)` | Ordinary assembly and the symbolic chain request the coordinates of a prepared node. Generate and validate square leaf operators or assemble child models and select their states. Return identity, operators, products, child records and, for a composite, indices and the uncoupled numerical Hamiltonian. Only child models may need solves here. |
| `resolved_stage(node, inputs, frame)` | Assembly attaches an occurrence's definition, values, aliases, expression and derivation to the frame's matrices. Return a `ResolvedRecipe` with shared assignments. Each stage keeps its own immutable declaration and scalar snapshot. |
| `assemble_symbolic_continuation(node; dressed_threads=nothing, tracking_threads=missing)` | Called by `assemble_node` for an unselected unary symbolic step. Walk to the source of its basis, construct that basis once, capture stages in input order and return the numerical model of the final expression. Pass through worker settings. |
| `assemble_composite(node; dressed_threads=nothing, tracking_threads=missing)` | Ordinary combination, explicit selection or a procedure with multiple inputs or new interactions. Use the same basis construction helper, then compile and track the requested model. |

1. `prepare_captured_node(definition, components; enforce_limits=true,
   path="target")` visits children first, derives each formula once and
   returns a disposable `BuildNode`. Reject undeclared atoms and unavailable
   scalar inputs before generating matrices.
2. `collect_required_products!(node, downstream)` accumulates all ordered
   words required by each stage and its consumers, including gates.
   Multiply words before projection. In particular, cache `P' * N^2 * P`
   even when `P' * N * P` is already available.
3. `assemble_node(node; dressed_threads, tracking_threads)` dispatches
   ordinary nodes through their existing numerical rules. For consecutive
   symbolic steps, walk back to the first node that supplies a basis.
   Generate leaf operators once or assemble the required upstream models,
   selections and tensor products once. Keep the full declaration tree.
4. Attach each occurrence's expression, resolved values and history to
   its assignments. Compile the **last** expression in the shared basis.
   For an isolated component, label by energy when dressing is enabled.
   On a product basis, use the selected child spectra as the starting
   Hamiltonian for tracking and ramp the difference to the final one.
   A pure selection inherits its eigensystem without another solve.
5. `build(device, recipe)` returns a numerical model. The gate overload
   feeds the same assembly path and returns a prepared gate. Neither
   mutates the user's declaration. Rebuild at a new operating point to
   obtain new assignments.

The first stage with a selection or distinct inputs determines how to
form the shared basis. Its children may still require numerical solves.
Use the final step's dressing settings for the shared calculation. An
upstream selection by occupation label still needs a labeled input.

### 4. Preserve reproducibility

Use `derive(device, recipe)` for a fresh symbolic tree. A numerical root
can have no local history even when its inputs have one. Use
`replay_derivation(model; path=(:upstream,))` to compare one such input
with the saved result. Named branches contribute their aliases to the path.
`graph`, registration, hashing, saving, loading and cached gate reuse do
not run the procedure. Preserve the existing schema and validate required
products, owners and dimensions during load.

## Migration and limits

- Existing constructors remain the reference interface. A handwritten
  recipe and a generated one can share a registry, gate or saved device.
  Replace nested calls a branch at a time. Use `recipe_equivalent` internally
  to verify declaration equality independently of generated names.
- Rebuilding a unary symbolic continuation now preserves coordinates.
  If the old calculation relied on rotation into the entire upstream
  eigenbasis, request it explicitly with `retain 0:(dimension-1)`.
  A saved model keeps the matrices it already had. Historical upstream
  records without assignments require a rebuild to populate those fields.
- Keep distinct symbolic histories even when stages share matrix storage.
  Treat the arrays as read-only during analysis. Changes to the arrays
  cannot update a stored reference Hamiltonian or its eigenstates.
- A procedure that introduces an unassigned oscillator or changes frames
  can be inspected with `mode=:analysis`. A numerical representation
  requires explicit generators and a physical mapping for its observables.
  The macro does not infer these from matching operator names.
- The supported grammar is a linear sequence per branch. Use named inputs
  for branching. External procedure bindings must be portable data.
  There is no new execution engine for arbitrary Julia code in saved files.

## Verification

| Test location | Required evidence |
| --- | --- |
| `test/recipes/macro.jl` | Named and anonymous factories, local scope, owner order, equivalent handwritten recipes, passive declaration, invalid syntax and options |
| `test/model/symbolic_stages.jl` | Non-diagonal inputs, preserved basis, no redundant intermediate solve, complete products, retained coordinates and individual stage records |
| `test/recipes/procedures.jl` | Both orders on 101 charge states, independent numerical reference, physical parameter controls and replay |
| `test/recipes/recipe_workflows.jl` | Branch composition, graph, registration, gate reuse, saved models and replay through input aliases |
| `test/io/procedures.jl` and existing model, gate and display suites | Historical records, invalid records, parameter precedence, tracking, reductions, reuse and stable ordinary behavior |
| `docs/src/user_guide/recipes.md` | Run the transmon and resonator examples in the docs environment. Check spectra, dimensions and matrix elements. |
