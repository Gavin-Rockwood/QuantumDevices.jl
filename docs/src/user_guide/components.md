# Components

Choose a qubit, resonator or transmon and its construction cutoff. This task
assumes the [first calculation](../getting_started/quickstart.md) and produces
symbolic component declarations ready for a model recipe.

## Choose the physical component

```@example components
using QuantumDevices
q = make_qubit(:q; frequency=1.0)
r = make_resonator(:r; frequency=2.5, dimension=4)
t = make_transmon(:t, 0.2, 5.0)
ft = make_flux_tunable_transmon(:ft, 0.2, 9.0; flux=0.2)
@assert t.parameters["EC"] == 0.2
@assert Set(keys(ft.variables)) == Set(["EC","EJmax","d","ng","flux"])
ft.hamiltonian
```

The result is the flux-tunable transmon's symbolic Hamiltonian. Constructors
record variables, idle values and operator factories; they generate no matrices
and perform no diagonalization.

| Component | Local variables | Operators | Construction basis |
| --- | --- | --- | --- |
| Qubit | `ν` | `x`, `y`, `z` | Two-state Pauli |
| Resonator | `ν` | `a`, `n` | Truncated Fock |
| Transmon | `EC`, `EJ`, `ng` | `jump`, `charge` | Finite charge |
| Flux-tunable transmon | `EC`, `EJmax`, `d`, `ng`, `flux` | `jump`, `charge` | Finite charge |

Hamiltonian inputs use `E/h` frequency units; `flux` means `Φext/Φ0`.

Continue the constructor example above with `q` alone; `r`, `t` and `ft` do not
join this model. Run the cells in order. Registration changes the device; only
the build generates matrices and diagonalizes the Hamiltonian.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Register the selected qubit</h3>
```

```julia
device = QuantumDevice(
    :component_flow,
)
add_component!(device, q)
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Capture the model definition</h3>
```

```julia
model_recipe = Recipe(
    device, [q],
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
<h3>3. Build the two-state model</h3>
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
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>4. Inspect its energies</h3>
```

```julia
energies = model.spectrum
```

```@raw html
</section>
```

```@raw html
</div>
```


Constructors declare the physics; recipes choose retained states; `build`
produces Hamiltonians and states. Continue to [build a model](models.md).

## Dimensions and convergence

For fixed and flux-tunable transmons, start with the default 101 charge
states. [Keep the lowest few energy eigenstates](recipes.md#Retain-the-lowest-transmon-levels)
after diagonalization with a selection such as `states=Dict(t => 0:2)`.

- `dimension`: default construction cutoff, stored on the component.
  Resonators require a positive integer; transmons require positive odd
  `2ncut + 1`, covering charge states `-ncut:ncut`.
- Explicit `Leaf.dimension` or recipe `initial_dims` takes precedence.
  Custom components without a default require a recipe dimension.
- Generator overrides replace functions, not the cutoff.
- Increase the construction cutoff and retained-state count independently to
  test convergence; see [projection](../explanations/projection.md).

A build at a new physical operating point recomputes the basis.
`make_hamiltonian(model, [variable])` changes coefficients in the existing basis;
see [runtime values](symbolics.md#Fixed-basis-runtime-values).

## Names and parameter maps

- `.variables`: local string aliases → atomic Symbolics variables.
- `.parameters`: the same aliases → finite concrete idle values.
- `.operators`: local strings → symbolic operators.
- `.operator_generators`: the same strings → numerical factory functions.
- `subscript=missing`: suffix variables with the component name, e.g. `EC_q1`.
  Use `nothing` for no suffix or a nonempty Symbol/string for a custom suffix.
- `label`: display name only; it does not affect parameter identity.

Equal symbolic names share a parameter and require consistent idle values.
Use actual variables as override keys and control targets; variables themselves
carry no idle value. See [parameter identities](symbolics.md).

## Custom components

Use `component_parameters(name; alias=value, ...)` and
`component_operators(name; local_name=dimension -> numerical_operator(dimension))`.
Pass their four maps plus `hamiltonian` and an optional `dimension` to
`Component(name; ...)`; see the complete [extension example](../development/extensions.md).

- Factories take exactly one positional dimension, without keyword arguments.
- Capture fixed settings in a closure, e.g. `dimension -> scale * num(dimension)`.
- Adapt dimension-independent functions as `dimension -> generator()`.
- Direct calls also supply dimensions, e.g. `r.operator_generators["n"](4)`.

## Hamiltonian corrections

Continue the constructor example to add resonator self-Kerr before registration:

```@example components
import Symbolics
K = Symbolics.variable(:K_r)
n = r.operators["n"]
r_kerr = apply_correction(r, K / 2 * n * (n - n^0);
    parameters=Dict("K" => (K, -0.02)))
@assert r_kerr.parameters["K"] == -0.02
@assert !haskey(r.parameters, "K")
r_kerr.hamiltonian
```

Here `n^0` is the identity on the resonator space. The returned Hamiltonian
includes Kerr and the original resonator remains unchanged.
Register `r_kerr` on the intended device to include the correction in numerical
assembly, diagonalization and subsequent projections.

- New parameters use `local_alias => (atomic_symbol, finite_default)`.
- Existing symbols/defaults are preserved. Conflicting aliases/defaults and
  unused declarations are rejected.
- Existing operators need no new factories. New same-owner atomic operators
  require explicit one-argument `operator_generators`; matrices are not inferred
  from names.
- Foreign and recipe-bound operators cannot enter a component correction.
- `apply_correction` preserves the component name but replaces no registered
  component and changes no saved snapshot. Use this path for self-Kerr.

## Device operator ownership and interaction membership

Continuing with the package import above, register two qubits and inspect their
coupling:

```julia
device = QuantumDevice(:pair)
q1 = add_component!(device, make_qubit(:q1))
q2 = add_component!(device, make_qubit(:q2))
device.operators[:q1]["x"]             # the physical symbolic operator
device.operators[q1.operators["x"]]    # :q1
coupling = add_interaction!(device,
    Interaction(:coupling, 0.01 * q1.operators["x"] * q2.operators["x"]))
device.interactions_for[:q1]           # (:coupling,)
device.interaction_components[:coupling] # (:q1, :q2)
get_operators(coupling, device)         # unique physical operators
get_components(coupling, device)       # [:q1, :q2]
```

The coupling belongs to both owners. Device indexes describe registered physical
interactions; recipe-local terms do not enter them.

Registration rules:

- Use `add_component!` and `add_interaction!` so validation and indexes update
  together. Registered interactions capture their symbolic definitions.
- Component identity is preserved. The supplied or returned registered component
  works in recipes and component-keyed lookups; a separate same-name object fails.
- Registration freezes operator declarations and generator keys. Existing
  generator values and component idle defaults remain editable and validated.
- Constructor dictionaries are copied; draft declarations remain editable.
  Callable identity and external mutable closure state remain the caller's concern.

Lookup rules:

- Operator keys accept `OperatorRef`, scoped/bound references or a registered
  component; composite expressions are rejected. Missing lookups throw.
- Inspection preserves first operator occurrence order. Without a device it
  inspects physical identities; with one it also validates registration.
- Membership values are immutable name tuples resolved through device registries.
  Each interaction is one hyperedge: zero owners for scalar terms, one for local
  terms, or several for couplings.
- Index displays group owners without changing data.
  `QuantumDevice(saved_context)` reconstructs independent definitions and indexes
  from a gate/calibration context; use its restored component objects.

Continue to [coupled models](models.md) or the [model API](../reference/models.md).
