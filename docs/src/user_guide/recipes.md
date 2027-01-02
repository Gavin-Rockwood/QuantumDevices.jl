# Recipes

Choose which components, couplings and states belong in a calculation before
building numerical matrices. Start with [component declarations](components.md).
A `Recipe` records these choices; `build` later produces a `NumericalModel`.

For reusable factories with ordered construction steps, see
[Recipes with Macros](recipes_with_macros.md).

## Declare a coupled model

This example defines a four-state qubit–resonator calculation. Frequencies are
GHz, compatible with times in ns. Supply couplings directly through
`interactions`; the constructor accepts physical component operator references.

The default `dressing=true` asks the later build to assign physical occupation
labels. It follows eigenstates while numerically ramping this recipe's new
couplings from zero to full strength. This is a labeling procedure, not an
applied pulse or time evolution. For example, `(1, 0)` identifies the branch
connected to the first excited qubit and the resonator ground state.
The recipe also overrides the qubit frequency to 1.1 GHz at this node.

```@example recipes
using QuantumDevices
device = QuantumDevice(:recipe_example)
q = add_component!(device, make_qubit(:q; frequency=1.0))
r = add_component!(device, make_resonator(:r; frequency=2.0, dimension=3))
coupling = Interaction(:coupling,
    0.01 * q.operators["x"] * (r.operators["a"] + r.operators["a"]'))
model_recipe = Recipe(device, [q, r]; name=:idle,
    states=Dict(q=>0:1, r=>0:1), interactions=[coupling],
    parameters=Dict(q.variables["ν"]=>1.1))
model_recipe
```

## Read the printed construction tree

Displaying `model_recipe` shows its planned build without generating matrices or
diagonalizing a Hamiltonian. `graph(model_recipe)` shows the same tree;
`graph(device, model_recipe)` can also resolve registered upstream names.

| Printed item | How to read it in this example |
| --- | --- |
| `target` and branches | The root is the current target; branches are upstream inputs, in tensor-factor order: `q`, then `r`. |
| `Initial dimension` | The captured component construction size: two for `q`, three for `r`. `initial_dims` can override the component default at capture. |
| `Retained states` | The selection on an input edge: `0:1` keeps two energy eigenstates of each input. It does not change the leaf's construction dimension. |
| `Projected dimension` | The product of retained input sizes: `2 * 2 = 4`, even though the resonator starts with three states. |
| `declared overrides` | Sorted parameter names assigned locally at that node. Values and inherited defaults are available through `.parameters`. |
| `local interactions` | Couplings added at this node, here `coupling`; upstream nodes retain their own interactions. |
| `Plan` and `Tracking` | Numerical steps the later build will perform, including whether it assigns occupation labels, inherits them or disables tracking. |
| `max_dimension` | The build's tensor-dimension limit at this node, not a bound on every solver allocation. Inspection does not enforce it. |

Continuing the example, inspect the effective frequency separately from the
tree's declaration list:

```@example recipes
@assert model_recipe.parameters[q.variables["ν"]] == 1.1
model_recipe.parameters[q.variables["ν"]]
```

## Build the declared model

Continue the registered `q`, `r` and `coupling` setup above. These cells show
the same definition and its numerical build.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Capture the coupled four-state definition</h3>
```

```julia
model_recipe = Recipe(
    device, [q, r];
    name=:idle,
    states=Dict(
        q=>0:1, r=>0:1,
    ),
    interactions=[coupling],
    parameters=Dict(q.variables["ν"]=>1.1),
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Build the coupled model</h3>
```

```julia
model = build(
    device, model_recipe,
)
```

```@raw html
</section>
```

```@raw html
</div>
```


The constructor captures `interactions=[coupling]`; `build(device, model_recipe)`
performs the numerical construction. Continue in [numerical models](models.md)
for spectra, operators and state access.

## Retain the lowest transmon levels

For a charge-basis transmon, diagonalize the single-device Hamiltonian in
**101 charge states** first. Both transmon constructors use this default,
covering charges from `-50` to `50`. Then select the lowest few **energy
eigenstates**. Here `0:2` keeps the ground state and two excited states.

```@example transmon_levels
using QuantumDevices
device = QuantumDevice(:transmon_levels)
q = add_component!(device, make_transmon(:q; EC=0.25, EJ=18.0))
low = Recipe(device, [q]; states=Dict(q => 0:2))
model = build(device, low)
@assert low.inputs.q.recipe.dimension == 101
@assert size(model.H) == (3, 3)
E = collect(model.spectrum)
(f01=E[2]-E[1], f12=E[3]-E[2])
```

The first two transitions are about 5.738 and 5.459 GHz. Setting
`dimension=3` would start from just the three charges `-1:1` and change
the spectrum. Use
`states` to control how many eigenstates enter a coupled model. For two
transmons retaining three levels each, the coupled basis has nine states.
Check convergence of the charge cutoff and the retained count independently.

## Mix symbolic and numerical steps

**Best practice is symbolic → numerical.** Make an approximation while you
can still inspect the full formula, then diagonalize that Hamiltonian and
choose the states to retain. The approximation can change which states
are lowest in energy.

Pass an SQT `@procedure` directly to `Recipe`. For example, use the transmon
above to expand its Hamiltonian. Expansion is exact, so the three lowest
energies should agree with the numerical recipe above.

```@example transmon_levels
import SymbolicQuantumTheory as SQT
procedure = SQT.@procedure (t,) begin
    @step expand
end
symbolic = Recipe(device, [q], procedure)
result = derive(device, symbolic)
@assert length(result.history.steps) == 1
low_expanded = Recipe(symbolic; states=0:2, dressing=false)
expanded_model = build(device, low_expanded)
@assert collect(expanded_model.spectrum) ≈ E
latex(expanded_model.recipe.hamiltonian)
```

`derive(device, symbolic)` returns the formula and step history without
generating matrices. `build(device, symbolic)` returns a numerical model
for all 101 states. The outer recipe above keeps the lowest three.

**`states` selects the inputs to its recipe.** Put the selection on the
outside to retain eigenstates of the rewritten Hamiltonian.

| Order | Declaration | Which Hamiltonian determines the three states? |
| --- | --- | --- |
| Rewrite, then select | `Recipe(Recipe(device, [q], procedure); states=0:2)` | The result of the procedure |
| Select, then rewrite | `Recipe(device, [q], procedure; states=Dict(q => 0:2))` | The original transmon Hamiltonian |

Every built recipe exposes the same fields. `model.recipe.hamiltonian`
holds the symbolic expression.
`model.recipe.operators` assigns each physical operator a matrix in the
model basis. `model.recipe.operator_products` holds the matrices for
complete products in that basis. The corresponding properties on `model`
refer to the same data. `model.H` is the numerical Hamiltonian at the
build parameters. Building again leaves the original declaration reusable.

### Write a reusable sequence with `@model_recipe`

Use an SQT `@procedure` to define the algebra. Use `@model_recipe` to choose
when to apply it and which states to keep. To see why the order matters,
double the charging energy from 0.25 to 0.50 GHz. This deliberately large
change makes the difference between the two retained bases easy to see.

```@example transmon_levels
double_charging = SQT.@procedure (t,) begin
    @step substitute charging => 2*charging
end

@model_recipe rewrite_first(t) begin
    energy = t.variables["EC"]
    @step symbolic double_charging bindings=(charging=energy,)
    @step retain 0:2
end

@model_recipe select_first(t) begin
    energy = t.variables["EC"]
    @step retain 0:2
    @step symbolic double_charging bindings=(charging=energy,)
end

target = rewrite_first(device, q)
graph(device, target)
```

Each macro defines a reusable `RawRecipe <: Recipe`. Calling it with components
in header order returns a `PreparedRecipe`; the device-first calls shown here
return concrete recipes. Local assignments run when the definition is evaluated.
See the [explicit-return workflow](recipes_with_macros.md) for component binding,
projection-frame capture with `bake`, and `@free` declarations.
The `bindings` keyword captures the physical variable that the procedure
calls `charging`. Use `derive` to run the algebra or `build` to get a model.

```@example transmon_levels
early = build(device, target)
late = build(device, select_first(device, q))
@assert isequal(early.recipe.hamiltonian, late.recipe.hamiltonian)
@assert replay_derivation(early; path=(:upstream,)).matches
@assert replay_derivation(late).matches
transition(m) = m.spectrum[2] - m.spectrum[1]
(rewrite_first=transition(early), select_first=transition(late))
```

Both models contain the same symbolic Hamiltonian. The first transition
is about **7.95006 GHz** when the new Hamiltonian determines the three
states and **8.72194 GHz** when the original Hamiltonian determines them.
In the second case the model can only represent states within the
original three-dimensional subspace.

Consecutive `symbolic` steps keep the construction basis. Each has its
own history. The numerical build diagonalizes the last expression when a
selection or final model needs its eigenstates. An outer `retain` step
adds an input called `:upstream`, so replay of the preceding symbolic
step uses `path=(:upstream,)`.

For a single component, the first symbolic step works in the generator's
coordinates. To express a formula in the full energy eigenbasis instead,
explicitly retain every state before that step, for example
`@step retain 0:100` for this transmon.

### Drop the pair creation and annihilation terms

Consider two resonators close to resonance, with coupling much smaller
than the sum of their frequencies. The exchange approximation keeps
`a'*b + a*b'` and drops simultaneous creation and annihilation. Here
we keep two levels on the left and three on the right. We use
`dressing=false` because the check only needs matrix elements in the
six-state product basis.

```@example mixed_recipe
using QuantumDevices
import SymbolicQuantumTheory as SQT

device = QuantumDevice(:resonators)
left = add_component!(device, make_resonator(:left; frequency=5.0, dimension=2))
right = add_component!(device, make_resonator(:right; frequency=5.2, dimension=3))
a, b = left.operators["a"], right.operators["a"]
coupling = Interaction(:coupling, 0.04*(a + a')*(b + b'))

exchange_only = SQT.@procedure (l, r) begin
    @step expand
    @step set_zero (l.a*r.a) (l.a'*r.a') exact=true
end
exchange = Recipe(device, [left, right], exchange_only;
    interactions=[coupling], dressing=false,
    assumptions=("near resonance", "weak coupling relative to the sum frequency"))
result = derive(device, exchange)
@assert length(result.history.steps) == 2
latex(result.output)
```

The component order binds `left` to `l` and `right` to `r`. Use
`systems=(:right, :left)` to reverse that order, or list a subset for a
procedure that takes fewer systems. Supply external data referenced by
name with the `bindings` keyword. The assumptions
document why you chose the approximation. They provide no error bound.
`derive` works without matrices. Compare `result.input` with `result.output`
and inspect `result.history.steps`. If a step names a coefficient with
`parameterize`, `result.expanded` restores its formula in terms of the
physical inputs.

Build both recipes in the same basis. The vacuum-to-pair matrix element
should fall from 0.04 GHz to zero while the one-excitation exchange stays
at 0.04 GHz.

```@example mixed_recipe
full = Recipe(device, [left, right]; interactions=[coupling], dressing=false)
original = build(device, full)
model = build(device, exchange)
@assert abs(original.H.data[1, 5]) ≈ 0.04
@assert abs(model.H.data[1, 5]) < 1e-12
@assert abs(model.H.data[2, 4]) ≈ 0.04
@assert replay_derivation(model).matches
(pair=abs(model.H.data[1, 5]), exchange=abs(model.H.data[2, 4]))
```

### Combine two branches

Use `combine` as the first step to join independent inputs. Here each
resonator contributes two levels. The interaction enters once, before
the exchange approximation. Keep `dressing=false` on each step when you
only need the spectrum.

```@example mixed_recipe
two_levels = @model_recipe (mode,) begin
    @step retain 0:1 dressing=false
end

@model_recipe exchange_pair(l, r) begin
    inputs = (left=two_levels(device, l), right=two_levels(device, r))
    x = l.operators["a"]
    y = r.operators["a"]
    link = Interaction(:link, 0.04*(x+x')*(y+y'))
    @step combine inputs=inputs interactions=[link] dressing=false
    @step symbolic exchange_only dressing=false
end

pair_recipe = exchange_pair(device, left, right)
pair_model = build(device, pair_recipe)
@assert size(pair_model.H) == (4, 4)
@assert replay_derivation(pair_model).matches
collect(pair_model.spectrum)
```

The four states span the two-by-two product basis. Moving `retain 0:1`
after `combine` would instead keep two states of the joint system.

### Apply a formula in a retained numerical basis

Sometimes the **full** Hamiltonian should determine the basis. To evaluate
the exchange approximation in its three lowest eigenstates, attach the
procedure to a new stage. Here `states=0:2` selects zero-based energy
indices from the full six-state model.

```@example mixed_recipe
retained = Recipe(full, exchange_only; states=0:2, dressing=false)
projected = build(device, retained)
P = hcat((original.states[i].data for i in 1:3)...)
@assert projected.H.data ≈ P' * model.H.data * P
collect(projected.spectrum)
```

The new formula still uses `left.a` and `right.a`. QuantumDevices evaluates
each complete operator product in the retained basis. For example,
`a'*a` contributes `P' * (a'*a) * P`. Multiplying the separately truncated
factors can give a different answer. The procedure stage computes a new
eigensystem. A plain `Recipe(full; states=0:2)` inherits the selected one.

For comparison, truncate the exchange model itself. The procedure now
belongs to the input named `:upstream`. Replay that step to check its
symbolic result against the captured one.

```@example mixed_recipe
early = build(device, Recipe(exchange; states=0:2, dressing=false))
@assert replay_derivation(early; path=(:upstream,)).matches
(approximate_first=collect(early.spectrum), select_first=collect(projected.spectrum))
```

Subtract the ground energy in each spectrum. The first transition is
about 4.99230 GHz when you approximate first and 4.99215 GHz when you
select first. The difference comes from the retained subspaces. Both
calculations use the same exchange formula.

`derive` shows the formulas throughout the tree. Numerical state selection
and projection happen during `build`. Use `graph(device, retained)` to
inspect the planned stages without running the procedure.

Use the default `mode=:same_basis` for rewrites that keep the original
operator coordinates. Use `mode=:analysis` for symbolic inspection of
representation changes. A numerical build rejects an analysis-only branch.
The procedure acts on the reference Hamiltonian. Declare gate drives and
observables separately, including any transformation they require.

## Choose whether to assign occupation labels

- Keep `dressing=true` when you need labels such as `(1, 0)` to distinguish
  physical occupations through coupling-induced mixing.
- Use `dressing=false` when you need only the final spectrum and eigenstates.
  It still includes every coupling and diagonalizes the final coupled
  Hamiltonian; it skips the labeling ramp and occupation labels.
- Integer `states` selections are zero-based energy indices. Occupation-tuple
  selections require upstream dressed labels and are resolved again on each
  build, including after parameter changes.

See [interaction-ramp labels](state_labeling.md) for ramp settings and diagnostics
near small gaps or ambiguous matches.

## Add interactions after construction

As an alternative, this continuation creates a separate recipe with the same
coupling. It does not add the coupling a second time to `model_recipe`.
After construction, use the recipe's local operator references:

```@example recipes
editable_recipe = Recipe(device, [q, r]; name=:editable,
    states=Dict(q=>0:1, r=>0:1))
add_interaction!(editable_recipe, Interaction(:coupling,
    0.01 * editable_recipe.inputs.q.operators.x *
    (editable_recipe.inputs.r.operators.a + editable_recipe.inputs.r.operators.a')))
graph(device, editable_recipe)
```

- `interactions=Interaction[]` is the default: no new couplings are included.
- `interactions=:auto` captures registered device interactions whose participants
  are selected and span at least two immediate inputs. Later device registrations
  do not change that capture.
- Couplings internal to a grouped upstream recipe already belong there; do not
  add them again at the downstream node.

## Reduce a coupled subsystem, then add another qubit

An upstream input is a `Recipe` defining a subsystem, not an already built
`NumericalModel`. This continuation keeps the lowest three eigenstates of the
**coupled** qubit–resonator model, then couples that subsystem to a second qubit:

```@example recipes
reduced = Recipe(model_recipe; states=0:2, name=:pair_three)
graph(device, reduced)
```

The root now reports three retained states. Its `upstream` branch keeps the
four-state coupled recipe underneath, with `0:2` selected on that input edge.
Continue by grouping the reduced pair with another qubit:

```@example recipes
q2 = add_component!(device, make_qubit(:q2; frequency=1.3))
link = Interaction(:link,
    0.005 * (r.operators["a"] + r.operators["a"]') * q2.operators["x"])
larger_recipe = Recipe(device, [q, r, q2]; name=:two_qubits_and_resonator,
    inputs=(pair=reduced,), interactions=[link])
graph(device, larger_recipe)
```

The tree shows `pair` and `q2` as the immediate inputs, with the original pair's
construction nested below `pair`. Its projected dimension is six. Continue to
build this definition and check the Hamiltonian dimension:

```@example recipes
model = build(device, larger_recipe)
@assert size(model.H) == (6, 6)
size(model.H)
```

The output is `(6, 6)`: three retained coupled-subsystem states times the second
qubit's two states. `states=0:2` selects coupled energy eigenstates, not three
uncoupled product states. Building recursively constructs the four-state
upstream model, projects its Hamiltonian and operators onto those three
selected eigenvectors, then assembles the six-state model with the new link.
The original qubit–resonator coupling remains inherited inside `pair`.

Continue the preceding reduction and second-qubit examples, using `device`,
`model_recipe`, `r` and the already registered `q2`. Run both independent
definition branches, then assemble and build. The original
coupling is inherited through `reduced`; `link` adds the second qubit coupling.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<div class="qd-code-flow__branches qd-code-flow__branches--join">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Retain three coupled pair states</h3>
```

```julia
reduced = Recipe(
    model_recipe;
    states=0:2,
    name=:pair_three,
)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Define the link to the registered second qubit</h3>
```

```julia
link = Interaction(
    :link,
    0.005 * (
        r.operators["a"] +
        r.operators["a"]'
    ) * q2.operators["x"],
)
```

```@raw html
</section>
```

```@raw html
</div>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Assemble using both A and B</h3>
```

```julia
larger_recipe = Recipe(
    device, [q, r, q2];
    name=
    :two_qubits_and_resonator,
    inputs=(pair=reduced,),
    interactions=[link],
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Build the six-state model</h3>
```

```julia
model = build(
    device, larger_recipe,
)
```

```@raw html
</section>
```

```@raw html
</div>
```


The `inputs=(pair=reduced,)` alias makes `pair` the first tensor factor;
uncovered components follow in the supplied component order, here just `q2`.
For explicit input selections use alias keys, such as `states=Dict(:pair=>0:1)`.
If adding a term afterward, the grouped resonator operator is available through
`larger_recipe.inputs.pair.operators.r.a`; the automatic qubit uses
`larger_recipe.inputs.q2.operators.x`.

You can also combine disjoint subsystem definitions directly. This continuation
expresses the same grouping with two explicit aliases:

```@example recipes
other_recipe = Recipe(device, [q2]; name=:other_qubit)
combined_recipe = Recipe(device, (pair=reduced, other=other_recipe);
    name=:combined, interactions=[link])
graph(device, combined_recipe)
```

Here tensor order is `pair`, then `other`; an explicit selection for the second
input uses `:other`, and its local operator path is
`combined_recipe.inputs.other.operators.q2.x`. Inputs must own disjoint
components. Registered upstream names are also accepted with the device first,
for example `Recipe(device, :idle; states=0:2)` after registering `:idle`.

Reusing an upstream definition does not automatically cache its numerical build.
Complete operator products are evaluated before projection; see
[projection and bases](../explanations/projection.md) and
[model reuse](../explanations/model_reuse.md).

## Other construction choices

- `initial_dims`: construction cutoffs for automatic component inputs only;
  omitted entries use each component's declared dimension.
- `max_dimension=1000`: limit the constructed tensor dimension; `0` disables it.
  This does not bound every solver allocation.
- `parameters=Dict()`: physical scalar assignments captured on this node;
  [build overrides](parameters.md) can select another operating point.
- `name=:idle`: a descriptive name; omission generates a UUID-string Symbol.

## Capture and edit a definition

Continuing the example, register the definition and obtain an editable copy.
Inspect the draft's tree to see that it preserves the captured construction:

```@example recipes
saved = add_recipe!(device, model_recipe)
trial = draft(saved)
@assert saved !== trial
graph(device, trial)
```

- `add_recipe!(device, recipe)` captures an immutable tree and reuses equivalent
  content already stored at `recipe.name`; different content at that name errors.
- `add_recipe!(device, :new_name, recipe)` requires an unused name, captures under
  that name and leaves the supplied recipe unchanged.
- `draft(saved)` returns an editable tree; `replace_recipe!` deliberately replaces
  an existing registered definition.

Captures preserve definitions and defaults independently of later registry edits;
they do not freeze mutable state hidden inside user closures. See
[device registries](devices.md), [parameter updates](parameters.md) and the
[recipe API](../reference/models.md).
