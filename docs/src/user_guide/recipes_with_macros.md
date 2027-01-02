# Recipes with Macros

Write a reusable sequence of model construction steps with `@recipe`, then
apply it to different components. Start with [component declarations](components.md)
and the [direct `Recipe` constructors](recipes.md). Both forms produce an ordinary
`Recipe`. Use `build` to produce the numerical Hamiltonian and states.

## Define a reusable factory

Keep the lowest two energy eigenstates of either resonator in a small device.
The construction cutoff is three states for each resonator. Retaining `0:1`
keeps the ground and first excited states. Frequencies and Hamiltonians use GHz,
compatible with times in ns.

`dressing=false` disables the default occupation-label tracking during build.
These examples compare spectra and dimensions, so they do not need that tracking.

```@example recipes_with_macros
using QuantumDevices

device = QuantumDevice(:macro_recipes)
left = add_component!(device, make_resonator(:left; frequency=4.0, dimension=3))
right = add_component!(device, make_resonator(:right; frequency=5.0, dimension=3))

@recipe low_levels(mode) begin
    @step retain 0:1 dressing=false
end

left_recipe = low_levels(device, left)
right_recipe = low_levels(device, right)
model = build(device, left_recipe)
right_model = build(device, right_recipe)
@assert size(model.H) == size(right_model.H) == (2, 2)
(left=collect(model.spectrum), right=collect(right_model.spectrum))
```

The two retained energies are `[0, 4]` GHz on the left and `[0, 5]` GHz on
the right. `@recipe low_levels(mode)` defines the function
`low_levels(device, mode)`. The device is always its first argument, followed
by components in header order. The name `device` is available inside the body.
Calling the factory captures a definition. Numerical work starts at `build`.

Continuing the example, the direct constructor gives the same result.

```@example recipes_with_macros
direct = Recipe(device, [left]; states=Dict(left=>0:1), dressing=false)
direct_model = build(device, direct)
@assert model.H.data ≈ direct_model.H.data
@assert collect(model.spectrum) ≈ collect(direct_model.spectrum)
graph(device, left_recipe)
```

The displayed tree can be inspected before building. Use
`QuantumDevices.@recipe` if another imported package exports the same macro name.

## Put symbolic algebra before selection

Use SymbolicQuantumTheory's `@procedure` for algebra and QuantumDevices'
`@recipe` for the construction order. The following continuation expands the
full Hamiltonian, then keeps its two lowest energy eigenstates. Expansion is
exact, so it preserves the spectrum in this example.

```@example recipes_with_macros
import SymbolicQuantumTheory as SQT

expand_hamiltonian = SQT.@procedure (mode,) begin
    @step expand
end

@recipe expanded_levels(mode) begin
    @step symbolic expand_hamiltonian dressing=false
    @step retain 0:1 dressing=false
end

model_recipe = expanded_levels(device, left)
expanded_model = build(device, model_recipe)
direct_symbolic = Recipe(device, [left], expand_hamiltonian; dressing=false)
direct_selected = Recipe(direct_symbolic; states=0:1, dressing=false)
@assert collect(expanded_model.spectrum) ≈ collect(build(device, direct_selected).spectrum)
@assert collect(expanded_model.spectrum) ≈ collect(model.spectrum)
collect(expanded_model.spectrum)
```

The `@step` lines inside `SQT.@procedure` describe algebra. Inside `@recipe`,
`@step symbolic` applies that procedure and `@step retain` selects the preceding
stage's output. Factory calls leave the procedure dormant. `derive` runs it
symbolically and `build` runs it as part of numerical construction.

For approximations that change the Hamiltonian, selecting first can give a
different retained subspace. See the [transmon example comparing both
orders](recipes.md#Write-a-reusable-sequence-with-@recipe) and the
[exchange approximation](recipes.md#Drop-the-pair-creation-and-annihilation-terms).

## Combine locally retained inputs

An anonymous `@recipe (mode,)` returns a factory you can store in a variable.
Continuing the same device, use it twice to make two-level inputs and combine
them with a weak coupling. Their tensor order is `left`, then `right`.

```@example recipes_with_macros
two_levels = @recipe (mode,) begin
    @step retain 0:1 dressing=false
end

@recipe coupled_pair(l, r) begin
    inputs = (left=two_levels(device, l), right=two_levels(device, r))
    a = l.operators["a"]
    b = r.operators["a"]
    coupling = Interaction(:coupling, 0.02*(a+a')*(b+b'))
    @step combine inputs=inputs interactions=[coupling] dressing=false
end

pair_recipe = coupled_pair(device, left, right)
pair_model = build(device, pair_recipe)
@assert size(pair_model.H) == (4, 4)
collect(pair_model.spectrum)
```

Each input contributes two energy eigenstates, giving a four-state product
basis. The input recipes supply the uncoupled subsystems. `combine` adds the
coupling once. Local assignments run when the factory is called. `combine`
must be the first recipe step, and later steps consume its output.

A `retain` after `combine` instead selects eigenstates of the joint model.
This continuation uses the coupled pair as one grouped input, so its coupling
is included once. It then keeps only two of the four coupled states.

```@example recipes_with_macros
@recipe lowest_pair(l, r) begin
    inputs = (pair=coupled_pair(device, l, r),)
    @step combine inputs=inputs dressing=false
    @step retain 0:1 dressing=false
end

joint_model = build(device, lowest_pair(device, left, right))
@assert size(joint_model.H) == (2, 2)
@assert collect(joint_model.spectrum) ≈ collect(pair_model.spectrum)[1:2]
collect(joint_model.spectrum)
```

A first `retain` on one component is a local selection, as in `low_levels`.
A first `retain` on multiple components selects their default combined model.
Use explicit input factories when you want local selections.

Continue with [combining branches and symbolic steps](recipes.md#Combine-two-branches),
[construction choices and captured definitions](recipes.md#Other-construction-choices),
or [numerical models](models.md). The [recipe API](../reference/models.md#Captured-model-definitions)
documents the constructors and macro.
