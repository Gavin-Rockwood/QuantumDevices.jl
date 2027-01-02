# Symbolic Hamiltonians

How does a symbolic approximation change the Hamiltonian you diagonalize?
Start with a charge-basis transmon, set its offset charge to zero, and
keep the three lowest energy eigenstates. You can inspect the derivation
before generating a single matrix.

**Symbolics.jl** represents real scalar inputs such as `EC` and `EJ`.
**SymbolicQuantumTheory.jl (SQT)** represents quantum operators, their
ordered products and the steps of a symbolic calculation. QuantumDevices
connects those expressions to the operators of a particular device.

## Inspect a component Hamiltonian

A transmon with offset charge `ng` has the Hamiltonian in frequency units

```math
H/h = 4 E_C (\hat n - n_g \hat I)^2 - \frac{E_J}{2}\hat J.
```

Here `J` connects neighboring charge states. The identity `n^0` places the
scalar offset on the same operator space as the charge `n`. The following
expression reproduces the Hamiltonian supplied by `make_transmon`.

```@example symbolic_transmon
using QuantumDevices
import SymbolicQuantumTheory as SQT
import Symbolics

device = QuantumDevice(:charge_example)
q = add_component!(device, make_transmon(:q; EC=0.25, EJ=18.0, ng=0.1))
n, J = q.operators["charge"], q.operators["jump"]
EC, EJ, ng = q.variables["EC"], q.variables["EJ"], q.variables["ng"]
H = 4EC*(n - ng*n^0)^2 - EJ*J/2
@assert H isa SQT.QExpr
@assert isequal(H, q.hamiltonian)
latex(H)
```

`q.variables["EC"]` identifies a variable. `q.parameters["EC"]` gives its
idle value of 0.25 GHz. Likewise, `n` is the physical operator
`op(:q, :charge)`. Its owner distinguishes it from the charge of another
transmon. `Sym` remains a compatibility alias for the native SQT expression
type.

## Record an approximation with `@procedure`

For this calculation, neglect the offset charge. Give the coefficient of
the charge square a short name, `K`, so you can trace it back to the
circuit parameters. Each SQT step receives the previous step's expression.

```@example symbolic_transmon
K = Symbolics.variable(:K)
zero_offset = SQT.@procedure (t,) begin
    @step substitute offset => 0
    @step expand
    @step simplify
    @step parameterize K => t.charge^2
end

symbolic = Recipe(device, [q], zero_offset; bindings=(offset=ng, K=K))
result = derive(device, symbolic)
@assert isequal(result.history[K], 4EC)
result.history[K]
```

The recipe binds `t` to the operator algebra of `q`. With several components,
the arguments follow the component order unless you supply `systems`.
The `bindings` keyword captures the external names used in the calculation.
The original component still has `ng=0.1`.

| Inspect | What you get |
| --- | --- |
| `latex(result.input)` | Original Hamiltonian, including offset charge |
| `latex(result.output)` | Rewritten formula with the name `K` |
| `result.history.steps` | The four operations in execution order |
| `result.history[K]` | The definition `4EC` |
| `latex(result.expanded)` | The formula for numerical evaluation, with `4EC` restored and the zero-offset approximation retained |

Use `EC` for a sweep of the charging energy. `K` is shorthand within the
derivation. Naming it adds no independent physical input.

## Choose the numerical basis with `@model_recipe`

Use `@procedure` for algebra and `@model_recipe` to place it before or after
numerical steps. Here the zero-offset formula determines which states are
lowest. The single-component build starts in the default **101 charge
states** from `-50` to `50`, then keeps three **energy eigenstates**.

```@example symbolic_transmon
@model_recipe low_levels(t) begin
    bindings = (offset=t.variables["ng"], K=K)
    @step symbolic zero_offset bindings=bindings
    @step retain 0:2
end

target = low_levels(device, q)
model = build(device, target)
@assert size(model.H) == (3, 3)
@assert isequal(model.recipe.hamiltonian, result.expanded)
@assert replay_derivation(model; path=(:upstream,)).matches
E = collect(model.spectrum)
(f01=E[2]-E[1], f12=E[3]-E[2])
```

The transitions are about 5.738 and 5.459 GHz. The equivalent handwritten
declaration is `Recipe(symbolic; states=0:2)`. Use `graph(device, target)`
to inspect the order of steps. Here `retain` is the final step, so the
symbolic history belongs to the input named `:upstream`.

**Prefer symbolic → numerical** when the approximation should determine
the retained states. Reverse the steps when the original Hamiltonian should
determine them. Consecutive symbolic steps share a basis and defer the
eigensolve. See [both orders compared](recipes.md#Mix-symbolic-and-numerical-steps)
and [combining two branches](recipes.md#Combine-two-branches).

## Inspect the resolved operator assignments

The expression keeps physical operator names even after projection. The
resolved recipe tells you what those names mean in the retained basis.

```@example symbolic_transmon
resolved = model.recipe
charge = OperatorRef(:q, :charge)
N = resolved.operators[charge]
N² = resolved.operator_products[((charge, false), (charge, false))]
@assert !isapprox(N², N^2)
(size(N), size(N²))
```

Both matrices are three by three. Each `false` denotes a factor without an
adjoint. If `P` contains the retained eigenvectors, the stored charge square
is `P' * n^2 * P`. Squaring `P' * n * P` loses contributions through
discarded states. Use `model.H` for the numerical reference and
`make_hamiltonian(model)` for a copy. See [projection](../explanations/projection.md).

A procedure that introduces an oscillator with new operators can be
inspected with `mode=:analysis`. Numerical construction requires declared
operator assignments in the chosen representation. A transformation of
the reference Hamiltonian leaves separately declared drives and
observables unchanged.

## Evaluate an ordered expression

Use `evaluate` when you already have matrices in a common basis. For a
three-level oscillator, compare two different operator orderings.

```@example symbolics
using QuantumDevices
import QuantumToolbox as QT
a = op(:r, :a)
operators = Dict(OperatorRef(:r, :a) => QT.destroy(3))
number = evaluate(a'*a, Dict(), operators)
reversed = evaluate(a*a', Dict(), operators)
@assert number ≈ QT.num(3)
@assert !isapprox(number, reversed)
Matrix(number.data)
```

`evaluate` multiplies the matrices you supply. For a projected model, use
the model's complete products as shown above. Scalar weights can include
Symbolics expressions such as `sqrt(EC)` and `cospi(flux)`. Use `val(x)` for
a standalone scalar expression. Before a numerical build, reduce operator
functions to sums of ordered products with scalar weights.

## Represent a complex drive with two real inputs

Give the in-phase and quadrature amplitudes separate identities. For a
lowering operator `a`, the Hermitian drive `z*a + (z*a)'` uses
`z = a_re + im*a_im`. At real input values 2 and 3 the two off-diagonal
matrix elements must be complex conjugates.

```@example drive_quadratures
using QuantumDevices
import Symbolics
import QuantumToolbox as QT

a_re, a_im = Symbolics.variable.((:a_re, :a_im))
a = op(:r, :a)
z = a_re + im*a_im
drive = z*a + (z*a)'
values = Dict(a_re => 2.0, a_im => 3.0)
operators = Dict(OperatorRef(:r, :a) => QT.destroy(2))
H = evaluate(drive, values, operators)
@assert H.data ≈ [0 2+3im; 2-3im 0]
Matrix(H.data)
```

For time dependence, bind a real waveform to each variable with a separate
[`Control`](gate_recipes.md). Keep both variables in the reference values,
even when one quadrature is zero at idle.

## Names, aliases, and idle values

- `q.variables["EC"]` is the atomic variable; `q.parameters["EC"]` is its idle
  value. Alias maps are explicit, never inferred from printed names.
- `component_parameters(name; EC=.25, EJ=18.)` creates both maps for custom
  components. Keys are local strings; numerical overrides use actual variables.
- `subscript=missing` uses component-name suffixes; `nothing` omits them;
  a nonempty Symbol/string supplies a suffix. Display `label` is independent.
- Equal Symbolics names define equal parameters, regardless of object identity
  or metadata. Shared suffixes deliberately share variables and require
  consistent idle defaults. Alias/suffix underscores can also collide.
- Distinct registered components require distinct names. For shared external
  variables, provide matching variable/default maps explicitly; names stay intact.
- Use atomic real scalar variables as declaration keys. Idle values, overrides
  and runtime inputs must be finite real numbers.

## Interactions

This standalone example adds a coupling of 0.02 GHz between two qubits.
The two `x` operators have distinct physical owners.

```@example symbolic_interaction
using QuantumDevices
import Symbolics
device = QuantumDevice(:coupled_qubits)
q1 = add_component!(device, make_qubit(:q1; frequency=1.0))
q2 = add_component!(device, make_qubit(:q2; frequency=1.2))
g = Symbolics.variable(:shared_coupling)
coupling = Interaction(:xx, g * q1.operators["x"] * q2.operators["x"])
recipe = Recipe(device, [q1, q2]; interactions=[coupling], parameters=Dict(g=>0.02))
latex(get_hamiltonian(device, recipe))
```

`coupling.variables` records the scalar input by its full symbolic name.
To [add an interaction after construction](recipes.md#Add-interactions-after-construction),
use the consuming recipe's local references, such as
`recipe.inputs.q1.operators.x`.

- `device.variables`: fresh full-name → variable view.
- `device.parameters`: fresh resolved-value/`missing` groups by consuming recipe
  and history location. Editing either view changes no device data.
- Independent roots may use different values. Conflicts within one root identify
  values and sources; missing values fail at build with required use sites.

See [parameter updates](parameters.md) for deliberate assignments and inventory.

## Fixed-basis runtime values

- `make_hamiltonian(model)`: static QuantumToolbox `QuantumObject`.
- `make_hamiltonian(model, [flux])`: `QobjEvo` reading `p[flux](t)`.
- `auto_time_dependence=false`: read `p[flux]` instead of a time function.
- Select a variable by its identity or an unambiguous full name. Use the
  same key in the runtime dictionary. Unselected scalars keep build values.

Scalar coefficients compile once; the construction basis and complete projected
products stay fixed. Rebuild to recompute the physical basis at another operating
point; see [model reuse](../explanations/model_reuse.md).

## Display and persistence

- `latex(expression; labels=Dict(...))` combines scalar mathematics and ordered
  operators. Labels change neither identities nor values; Symbolics owns scalar
  display without global printing overrides from this package.
- Recipe/calibration captures preserve aliases, maps and symbolic equality
  independently of later dictionary edits, excluding external closure state.
- [Folder bundles](persistence.md#Symbolic-expressions-and-older-folders)
  store the SQT declaration and bindings. A saved model also keeps its
  derivation history and operator assignments. Loading the bundle leaves
  the procedure dormant. Use `replay_derivation` to run it explicitly.

Continue to [model construction](models.md) or the
[symbolic API](../reference/symbolics.md).
