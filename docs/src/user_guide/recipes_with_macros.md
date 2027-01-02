# Recipes with Macros

Reduce a coupled transmon device in stages, then reuse selected projection
frames across flux points. Start with [component declarations](components.md)
and the [direct `Recipe` constructors](recipes.md). `@model_recipe` records the
construction as a reusable `RawRecipe <: Recipe`. Bind components to obtain a
`PreparedRecipe`, use `bake` to capture projection frames, then call `build` for
the numerical Hamiltonian and states.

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

@assert staged_processor isa RawRecipe
@assert staged_processor isa Recipe
@assert staged_processor.inputs == (:q1, :c, :q2)
prepared = staged_processor(q1, c, q2)
@assert prepared isa PreparedRecipe
@assert prepared.recipe === staged_processor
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
@assert baked isa BakedRecipe
reference = build(baked)
@assert reference isa NumericalModel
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

### Compare label diagnostics across builds

Similar spectra do not guarantee equally reliable occupation labels. A regular
fresh build without explicit `at` references dresses product states along the
interaction ramp at the requested bias. A changed baked stage whose frame stays
fixed instead matches already dressed reference states to the target eigenstates
in one transition. Adaptive downstream stages may dress again or inherit labels.
Their ambiguity counts can therefore describe different tracking paths.

Continue the same example to inspect each shared occupation label at flux 0.21.
A fixed-frame evaluation carries its reference's earlier low-overlap and
degeneracy warnings forward. The cumulative diagnostic includes those warnings
and any raised by the new match.

```@example staged_macro_recipes
fresh = build(device, prepared; parameters=Dict(flux=>0.21))
common_keys = intersect(collect(reference.labeling.keys),
    collect(shifted.labeling.keys), collect(fresh.labeling.keys))

function label_diagnostic(model, key)
    diagnostic = model.labeling.diagnostics(key)
    return (minimum_overlap=diagnostic.minimum_overlap,
        low_overlap=diagnostic.low_overlap, degenerate=diagnostic.degenerate,
        ambiguous=diagnostic.ambiguous)
end

[(occupation=key, reference=label_diagnostic(reference, key),
    baked=label_diagnostic(shifted, key), fresh=label_diagnostic(fresh, key))
    for key in common_keys]
```

`minimum_overlap` is the weakest matched **squared** overlap on the recorded
path. The default low-overlap threshold is 0.5. `ambiguous` is true when either
`low_overlap` or `degenerate` is true. The intersection above avoids assuming
every build retains the same labels. Direct ket overlaps additionally require
compatible coordinates when projection bases differ.

For a model returned by `build(baked)`, inspect which phase contributed each
warning with `model.labeling.accuracy.phases(key)`.

```@example staged_macro_recipes
@assert all(isnothing(reference.labeling.accuracy.phases(key).evaluation)
    for key in reference.labeling.keys)

[(occupation=key, phases=shifted.labeling.accuracy.phases(key),
    cumulative=label_diagnostic(shifted, key)) for key in common_keys]
```

Each phase contains a `LabelDiagnostic` or `nothing` when it contributed no
diagnostic. `baking` includes the captured reference history, including explicit
projection anchors. `evaluation` includes matches performed for this build.
An unchanged build at baked defaults has no evaluation contribution. Adaptive
stages carry their selected input histories into the new ramp. A replaced parent
ramp contributes no history to that rebuilt stage.

The model display reports cumulative ambiguity and a breakdown by phase.
One occupation can be ambiguous in both phases, so adding phase counts can
double-count it. Cumulative minima use the weakest overlap, log overlaps add,
and warning flags combine per occupation. Each stage keeps its chosen threshold.
Earlier saved results cannot recover discarded history. Rebuild their source
recipes to obtain complete diagnostics. Ordinary direct builds and older results
may omit `accuracy.phases`.

See [reading tracking diagnostics](tracking.md#Read-continuity-diagnostics) and
[tracking semantics](../explanations/state_tracking.md) for their interpretation.

For parallel dressing and label tracking, both `bake` and either form of `build`
accept worker limits:

- `dressed_threads=nothing` uses each recipe's `dressing_options.thread_count`
  for diagonalizing dressing samples; a positive integer overrides it.
- `tracking_threads=missing` inherits that dressed worker count for overlap
  tracking; a positive integer sets an independent limit.

Continue the same example with a shared choice of five workers:

```julia
workers = (dressed_threads=5, tracking_threads=5)
baked = bake(device, prepared; workers...)
shifted = build(baked; parameters=Dict(flux=>0.21), workers...)
direct = build(device, prepared; parameters=Dict(flux=>0.21), workers...)
```

Start Julia with enough default-pool threads, for example `julia --threads=5`.
The actual worker count is capped by available default-pool threads and the
sample or overlap work at that stage. These keywords are independent of BLAS
thread settings.

`PreparedRecipe` keeps the reusable definition in `.recipe`, the bound physical
header roles in `.inputs`, and keyword values in `.arguments`. The reusable
recipe itself exposes the ordered role names in `.inputs`. Materialization
resolves device registrations without building matrices. Local assignments, tuple destructuring and nested recipe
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

## Freeze affected projections with `@free`

Continue the transmon example with a direct three-input combination. Declare
`@free c.flux` before the first projection involving the coupler. It fixes every
later affected projection at the coupler's default flux, including the final
selection. The two qubit branches keep their usual projection behavior.

```@example staged_macro_recipes
@model_recipe processor(q1, c, q2) begin
    @free c.flux
    system = combine(retain(q1, 0:2), retain(c, 0:3), retain(q2, 0:2);
        interactions=:auto)
    return retain(system, 0:1, 0:1, 0:1)
end

@assert processor isa RawRecipe
@assert processor isa Recipe
@assert processor.inputs == (:q1, :c, :q2)
prepared = processor(q1, c, q2)
@assert prepared.recipe === processor
@assert prepared.inputs == (q1=q1, c=c, q2=q2)
baked = bake(device, prepared)
model = build(baked; parameters=Dict(c.variables["flux"]=>0.21))
@assert size(model.H) == (8, 8)
# Bind the same reusable definition again without changing the earlier capture.
another_prepared = processor(q1, c, q2)
@assert another_prepared.recipe === processor
collect(model.spectrum)
```

The final three ranges keep dressed occupation labels with zero or one
excitation in each factor, ordered `q1`, `c`, `q2`. They select eight states
from the 36-state product of locally retained inputs. These cutoffs demonstrate
the workflow; check convergence before using them for a physical prediction.

Use `@free c.flux => 0.3` to capture affected projectors at an explicit reference
flux. Multiple declarations accumulate for subsequent projections. A declaration
after an affected projection is rejected; put it before that branch's first
`retain`. Per-stage `free=(flux,)` and `at=(flux=>0.20,)` remain available for
individual choices, as in the adaptive example above. `@free` belongs to the
explicit-return grammar and cannot be mixed with ordered `@step` syntax.

## Use ordered steps

The ordered `@step` form also defines a reusable `RawRecipe`. The examples below
use its device-first call to obtain a concrete recipe directly.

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

@model_recipe low_levels(mode) begin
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
the right. `@model_recipe low_levels(mode)` defines a callable `RawRecipe`.
`low_levels(mode)` binds the component and returns a `PreparedRecipe`, deferring
its ordered body until materialization. `low_levels(device, mode)` supplies the
device context immediately and returns a concrete recipe. The name `device` is
available inside ordered-step bodies. Numerical work starts at `bake` or `build`.

Continuing the example, the direct constructor gives the same result.

```@example recipes_with_macros
direct = Recipe(device, [left]; states=Dict(left=>0:1), dressing=false)
direct_model = build(device, direct)
@assert model.H.data ≈ direct_model.H.data
@assert collect(model.spectrum) ≈ collect(direct_model.spectrum)
graph(device, left_recipe)
```

The displayed tree can be inspected before building.

## Put symbolic algebra before selection

Use SymbolicQuantumTheory's `@procedure` for algebra and QuantumDevices'
`@model_recipe` for the construction order. The following continuation expands the
full Hamiltonian, then keeps its two lowest energy eigenstates. Expansion is
exact, so it preserves the spectrum in this example.

```@example recipes_with_macros
import SymbolicQuantumTheory as SQT

expand_hamiltonian = SQT.@procedure (mode,) begin
    @step expand
end

@model_recipe expanded_levels(mode) begin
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

The `@step` lines inside `SQT.@procedure` describe algebra. Inside `@model_recipe`,
`@step symbolic` applies that procedure and `@step retain` selects the preceding
stage's output. Factory calls leave the procedure dormant. `derive` runs it
symbolically and `build` runs it as part of numerical construction.

For approximations that change the Hamiltonian, selecting first can give a
different retained subspace. See the [transmon example comparing both
orders](recipes.md#Write-a-reusable-sequence-with-@model_recipe) and the
[exchange approximation](recipes.md#Drop-the-pair-creation-and-annihilation-terms).

## Combine locally retained inputs

An anonymous `@model_recipe (mode,)` returns a `RawRecipe` you can store in a variable.
Continuing the same device, use it twice to make two-level inputs and combine
them with a weak coupling. Their tensor order is `left`, then `right`.

```@example recipes_with_macros
two_levels = @model_recipe (mode,) begin
    @step retain 0:1 dressing=false
end

@model_recipe coupled_pair(l, r) begin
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
@model_recipe lowest_pair(l, r) begin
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
