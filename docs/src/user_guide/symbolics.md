# Symbolic Hamiltonians

Declare a Hamiltonian whose scalar parameters and ordered quantum operators stay
separate. This task assumes [component declarations](components.md); it ends
with a numerical Hamiltonian in a specified construction basis.

## Evaluate an ordered expression

This complete three-state charge-basis example uses `EC` and `EJ` in frequency
units `E/h`:

```@example symbolics
using QuantumDevices
import Symbolics
import QuantumToolbox as QT
variables, idle = component_parameters(:q; EC=0.25, EJ=18.0)
EC, EJ = variables["EC"], variables["EJ"]
n, J = op(:q, :charge), op(:q, :jump)
expression = 4EC*n^2 - EJ*J/2
operators = Dict(OperatorRef(:q,:charge)=>QT.num(3)-1,
                 OperatorRef(:q,:jump)=>QT.destroy(3)+QT.destroy(3)')
defaults = Dict(variables[alias]=>value for (alias,value) in idle)
H = evaluate(expression, defaults, operators)
@assert H ≈ 4*0.25*operators[OperatorRef(:q,:charge)]^2 -
    18*operators[OperatorRef(:q,:jump)]/2
size(H)
```

The result is `(3, 3)`. The assertion checks the declared operator formula against
its numerical evaluation; operator multiplication happens in the supplied basis.

The cells below restate the complete example without its output. Run the shared
setup first, then both independent input branches before evaluating. No recipe
or model build is needed.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Declare scalar identities and idle values</h3>
```

```julia
using QuantumDevices
import Symbolics
import QuantumToolbox as QT
variables, idle =
    component_parameters(
        :q;
        EC=0.25,
        EJ=18.0,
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
<h3>A. Declare the ordered expression</h3>
```

```julia
EC, EJ = (
    variables["EC"],
    variables["EJ"],
)
n, J = (
    op(:q, :charge),
    op(:q, :jump),
)
expression = 4EC*n^2 - EJ*J/2
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Supply numerical inputs</h3>
```

```julia
operators = Dict(
    OperatorRef(
        :q, :charge,
    ) => QT.num(3)-1,
    OperatorRef(
        :q, :jump,
    ) => (
        QT.destroy(3) +
        QT.destroy(3)'
    ),
)
defaults = Dict(
    variables[alias] => value
    for (alias, value) in idle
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
<h3>2. Evaluate using both A and B</h3>
```

```julia
H = evaluate(
    expression,
    defaults,
    operators,
)
```

```@raw html
</section>
```

```@raw html
</div>
```


Inputs supply scalar values and numerical operators in the same basis.
Use ordinary Symbolics scalar expressions (`sqrt(EC)`, `cospi(flux)`, products).
`val(number)` inserts an explicit scalar leaf when needed.

- Quantum `Sym` products preserve order: `a*b` differs from `b*a`.
- Adjoint reverses product order; scalar arithmetic never makes operators commute.
- Scalar functions of quantum operators are outside the sum/product compiler.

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
- Declaration keys are atomic scalar variables, not expressions. Idle values and
  overrides are finite concrete numbers.

## Interactions

This standalone example adds a coupling in GHz and assigns its operating value
on the consuming recipe:

```julia
using QuantumDevices
import Symbolics
device = QuantumDevice(:coupled_qubits)
q1 = add_component!(device, make_qubit(:q1; frequency=1.0))
q2 = add_component!(device, make_qubit(:q2; frequency=1.2))
recipe = Recipe(device, [q1, q2])
g = Symbolics.variable(:shared_coupling)
interaction = Interaction(:exchange,
    g * recipe.inputs.q1.operators.x * recipe.inputs.q2.operators.x)
add_interaction!(recipe, interaction)
recipe.overrides[g] = 0.02
model = build(device, recipe)
```

`interaction.variables` discovers every scalar identity by full symbolic name;
the interaction retains its expression and metadata.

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
- Runtime keys are actual variables; all unselected scalars keep build values.

Scalar coefficients compile once; the construction basis and complete projected
products stay fixed. Rebuild to recompute the physical basis at another operating
point; see [model reuse](../explanations/model_reuse.md).

## Display and persistence

- `latex(expression; labels=Dict(...))` combines scalar mathematics and ordered
  operators. Labels change neither identities nor values; Symbolics owns scalar
  display without global printing overrides from this package.
- Recipe/calibration captures preserve aliases, maps and symbolic equality
  independently of later dictionary edits, excluding external closure state.
- Raw JLD2/Symbolics round trips depend on installed versions. Folder bundles use
  explicit scalar AST records and registered operation IDs; unsupported operations
  or metadata require codecs. Legacy pulse persistence is unchanged.

Continue to [model construction](models.md) or the
[symbolic API](../reference/symbolics.md).
