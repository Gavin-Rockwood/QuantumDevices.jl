# Recipes

Choose which components, couplings and states belong in a calculation before
building numerical matrices. Start with [component declarations](components.md).
A `Recipe` records these choices; `build` later produces a `NumericalModel`.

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
