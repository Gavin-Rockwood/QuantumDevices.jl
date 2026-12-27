# Projection and model bases

After [building a coupled model](../tutorials/coupled_models.md), distinguish its
construction coordinates from energy eigenstates and retained states. This matters
when compiling operator products or comparing independently rebuilt models.

## Project a complete operator word

Let P map a retained basis into a component's parent basis. A retained operator is

```math
A_{\mathrm{ret}}=P^\dagger A P.
```

For a product, the physically compiled expression is

```math
(AB)_{\mathrm{ret}}=P^\dagger ABP,
```

which generally differs from `(P† A P)(P† B P)`: the latter inserts `PP†` between
factors and removes parent-space excursions. QuantumDevices groups each ordered
operator word by component, multiplies in its parent basis, projects once, and
then tensors the retained factors.

```@example projection
using QuantumDevices, QuantumToolbox, LinearAlgebra
A = QuantumObject([0.0 1 0; 1 0 1; 0 1 0])
operators, operator_generators = component_operators(:c;
    x=dimension -> A)
c = Component(:c; variables=Dict(), parameters=Dict(), operators,
    operator_generators, dimension=3, hamiltonian=val(0)*operators["x"])
device = QuantumDevice(:projection)
add_component!(device,c)
recipe = Recipe(device,[c];states=Dict(c=>0:1),dressing=false)
gate = build(device,GateRecipe(recipe;duration=1.,
    terms=[Interaction(:square,recipe.inputs.c.operators.x^2)]))
compiled = make_hamiltonian(gate)
naive = gate.model.operators[OperatorRef(:c,:x)]^2
@assert !(compiled ≈ naive)
(Matrix(compiled.data), Matrix(naive.data))
```

This distinction applies to both idle and gate expressions. Individual
`model.operators` are useful for measurements and inspection, but multiplying
them is not a substitute for compiling a parent-space symbolic operator word.

Continuing the complete three-state `projection` example above, reuse its
`device` and `recipe` (`dressing=false`). Run cell 1 and both branches before
cell 3. Branch B is a comparison, not a compilation procedure. `different` is
`true`: projecting the complete square retains parent-space excursions that
multiplying projected factors removes.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Build with the complete square term</h3>
```

```julia
input = recipe.inputs.c
square = Interaction(
    :square,
    input.operators.x^2,
)
gate = build(
    device,
    GateRecipe(recipe;
        duration=1.,
        terms=[square]),
)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<div class="qd-code-flow__branches qd-code-flow__branches--join">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Compile the projected product</h3>
```

```julia
compiled =
    make_hamiltonian(gate)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Compare with projected factors</h3>
```

```julia
operators =
    gate.model.operators
naive = operators[
    OperatorRef(:c, :x),
]^2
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
<h3>3. Compare both expressions</h3>
```

```julia
different = !(
    compiled ≈ naive
)
```

```@raw html
</section>
```

```@raw html
</div>
```

## Identify the coordinates

Built-in transmon leaf operators stay in their charge construction basis. A
composite explicitly selects eigenvector columns from each upstream model;
these columns form `P`, and their tensor product defines its new construction
basis. The composite Hamiltonian and complete projected products stay in that
basis after dressing/diagonalization. Its exposed eigenstates use the same
coordinates, so `H * state = energy * state` holds directly.

A pure reduction from one upstream coupled recipe uses selected dressed
eigenvectors as its construction basis. It is naturally diagonal, preserving
inherited labels and diagnostics without another solve. Changing physical inputs
may change the selected upstream eigenvectors; compare physical observables or
use explicit transports when comparing independently rebuilt bases.

For a [symbolic procedure](../user_guide/recipes.md#Mix-symbolic-and-numerical-steps),
prefer applying the approximation before numerical diagonalization and
truncation. A sequence of symbolic steps preserves the current construction
basis and the physical operator names. In particular, a rewrite on a
single untruncated transmon keeps charge coordinates. A `retain` step
selects eigenvectors of the Hamiltonian at that point. Subsequent
rewrites evaluate complete operator products in that selected basis.

See [model reuse](model_reuse.md) for required cached complete products and
[state transports](state_tracking.md#When-transports-are-needed) when the selected
upstream basis changes between samples.
