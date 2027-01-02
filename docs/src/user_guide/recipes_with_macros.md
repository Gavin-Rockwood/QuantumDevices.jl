# Recipes with Macros

Reduce a coupled transmon device in stages, then reuse selected projection
frames across flux points. Start with [component declarations](components.md)
and the [direct `Recipe` constructors](recipes.md). `@recipe` records the
construction; `build` produces the numerical Hamiltonian and states.

## Name intermediate subsystems

This example reduces each charge-basis transmon before joining it to the next
subsystem. The small seven- and nine-state charge cutoffs keep the demonstration
quick; increase them and the retained counts for convergence studies.
Hamiltonians use GHz, compatible with times in ns. Flux is in units of the
superconducting flux quantum.

`free=(flux,)` keeps that stage's projection columns fixed while its Hamiltonian
changes with flux. The final selection below stays adaptive. Registered charge
couplings enter once, at the join that first contains both participants.

```@example staged_macro_recipes
using QuantumDevices

device = QuantumDevice(:staged_processor)
q1 = add_component!(device, make_transmon(:q1, 0.25, 18.0; dimension=7))
c = add_component!(device, make_flux_tunable_transmon(:c, 0.30, 32.0;
    flux=0.20, dimension=9))
q2 = add_component!(device, make_transmon(:q2, 0.27, 19.0; dimension=7))
add_interaction!(device, Interaction(:left_link,
    0.01 * q1.operators["charge"] * c.operators["charge"]))
add_interaction!(device, Interaction(:right_link,
    0.01 * c.operators["charge"] * q2.operators["charge"]))

@recipe staged_processor(q1, c, q2) begin
    flux = c.variables["flux"]
    left = retain(q1, 0:2)
    center = retain(c, 0:3; free=(flux,))
    right = retain(q2, 0:2)
    pair = combine(left, center; interactions=:auto)
    reduced_pair = retain(pair, 0:5; free=(flux,))
    system = combine(reduced_pair, right; interactions=:auto)
    return retain(system, 0:7)
end

prepared = staged_processor(q1, c, q2)
@assert prepared isa PreparedRecipe
@assert prepared.inputs.c === c
model_recipe = materialize_recipe(device, prepared)
@assert model_recipe isa Recipe
graph(device, model_recipe)
```

The first pair has 3 × 4 = 12 states and keeps six. Joining its six states to
three `q2` levels gives 18 states; the returned definition keeps eight joint
energy eigenstates. The tensor order is `q1`, `c`, `q2`. A single range selects
energy ranks. Multiple ranges, such as `retain(system, 0:1, 0:0, 0:1)`, select
dressed occupation labels in that order.

Continue the same example to capture reference frames and evaluate a nearby flux.
Each `build(baked)` starts from the captured defaults; overrides do not accumulate.

```@example staged_macro_recipes
flux = c.variables["flux"]
baked = bake(device, prepared)
reference = build(baked)
shifted = build(baked; parameters=Dict(flux=>0.21))
@assert size(reference.H) == size(shifted.H) == (8, 8)
@assert shifted.parameters[flux] == 0.21

# The device-first call captures the same definition immediately.
device_recipe = staged_processor(device, q1, c, q2)
@assert collect(build(device, device_recipe).spectrum) ≈ collect(reference.spectrum)
(reference=collect(reference.spectrum), shifted=collect(shifted.spectrum))
```

The two spectra describe the same retained hierarchy at different operating
points. The coupler and pair projection frames stay fixed, while the final eight
states are selected again. Add `free=(flux,)` to the final `retain` to freeze that
projection too. Use `at=(flux=>0.20,)` alongside `free` when its projector needs a
reference point different from the evaluated value. These choices belong to the
projection that owns the frame and leave `recipe.overrides` unchanged.

`PreparedRecipe` preserves the physical header roles in `.inputs` and keyword
values in `.arguments`; materialization resolves device registrations without
building matrices. Local assignments, tuple destructuring and nested recipe
calls can name intermediate results. Every declared stage must feed the explicit
`return`. Keep symbolic procedures before `retain` or `numerical`.
`numerical(source; dimension=7)` or ordered `dimensions=(7, 9)` sets existing
component construction dimensions; arbitrary new operator representations are
not supported.

`GateRecipe(prepared; duration=1.0)` accepts the declaration directly.
`build(device, gate_recipe)` materializes and captures its concrete recipe tree.
`add_gate!` also captures that tree for registration; saving the registered device
preserves it, including projection references and free identities. Use
`detach(device, gate_recipe)` for an independent concrete gate before standalone
save. Loading restores defining data without executing macro bodies or symbolic
procedures. Bake a restored definition to recreate reusable frames.

## Use ordered steps

The legacy `@step` form remains available for short linear constructions. These
factories take the device first and return ordinary recipes.

### Define a reusable factory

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
