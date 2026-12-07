# Your first qubit rotation

Can a constant control transfer a two-level qubit from `|0⟩` to `|1⟩` and implement
an X gate? This example builds the Hamiltonian, evolves it for 1 ns and checks
both population transfer and coherent gate infidelity. First complete
[installation](overview.md); basic Julia and Pauli matrices are enough.

Hamiltonians use `E/h` in cycles per time: choose GHz and ns here. With zero idle
frequency, `H/h = 0.25 X` gives `U(1 ns) = exp(-i π X/2) = -i X`.
Built-in `evolve` applies the `2π` conversion internally.

```@example first_rotation
using QuantumDevices, QuantumToolbox
import Symbolics

device = QuantumDevice(:rotation)
q = add_component!(device, make_qubit(:q; frequency=0.0))
model_recipe = draft(Recipe(device, [q]))
A = Symbolics.variable(:drive_amplitude)
model_recipe.overrides[A] = 0.0

drive = Interaction(:drive, A * model_recipe.inputs.q.operators.x)
pulse = Pulse(Constant(; duration=1.0); amplitude=0.25)
gate_recipe = GateRecipe(model_recipe;
    terms=[drive], controls=[Control(:drive, A, pulse)])
prepared = build(device, gate_recipe)
result = evolve(prepared; saveat=range(0, 1; length=41),
    abstol=1e-9, reltol=1e-9)

basis_states = [basis(2, 0), basis(2, 1)]
M = gate_matrix(result; states=basis_states)
target = ComplexF64[0 1; 1 0]
population = abs2(M.data[2, 1])
infidelity = gate_infidelity(target, M)
@assert isapprox(population, 1; atol=1e-7)
@assert infidelity < 1e-7
(target_population=population, gate_infidelity=infidelity)
```

The output should show target population close to one and gate infidelity below
`1e-7`; the assertions check that tolerance rather than an exact solver printout.
The tighter solver tolerances support these accuracy checks for this small problem.

## From control to result

Continue the complete `first_rotation` example above. These cells show its
build, evolution and measurement in order; `basis_states` is the explicit Pauli
basis defined there. They repeat the calculation only if run again.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Build the physical gate</h3>
```

```julia
prepared = build(
    device, gate_recipe,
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
<h3>2. Evolve for 1 ns</h3>
```

```julia
result = evolve(
    prepared;
    saveat=range(
        0, 1; length=41,
    ),
    abstol=1e-9,
    reltol=1e-9,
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
<h3>3. Measure ordered amplitudes</h3>
```

```julia
M = gate_matrix(
    result;
    states=basis_states,
)
```

```@raw html
</section>
```

```@raw html
</div>
```


- `model_recipe` defines one Pauli qubit; zero frequency removes idle precession.
- `A` has zero idle value. The control replaces it with the pulse's coefficient.
- `amplitude=0.25` sets the coefficient in GHz; `duration=1.0` sets ns.
- `saveat` requests output samples; `abstol` and `reltol` support the accuracy checks.

Building captures a numerical reference model and control values. A nonzero idle
frequency would remain during evolution; no rotating frame or RWA is automatic.

## Read the result

- `basis_states` explicitly orders the Pauli kets `|0⟩`, `|1⟩`. The zero idle
  Hamiltonian is degenerate, so energy ordering cannot identify those kets.
- Matrix columns are inputs and rows are outputs. `abs2(M.data[2, 1])` is the
  `|0⟩ → |1⟩` population transfer.
- Population tests one input. `gate_infidelity` also tests coherent action on
  superpositions: relative phases count; the common phase `-i` does not.
- Projection preserves loss outside the output subspace without renormalizing it.

See [units, bases and metrics](../explanations/conventions.md) for the conventions.

Continue the preceding example to inspect the motion halfway through the pulse:

```@example first_rotation
midpoint = argmin(abs.(result.times .- 0.5))
M_half = gate_matrix(result; states=basis_states, step=midpoint)
@assert isapprox(abs2(M_half.data[2, 1]), 0.5; atol=1e-7)
abs2.(M_half.data[:, 1])
```

At 0.5 ns the populations are approximately `[0.5, 0.5]`: the rotation has reached
a coherent superposition, not yet the final state transfer. These probabilities
alone do not reveal its relative phase.

## Next calculation

[Plot populations in a superposition basis](../user_guide/gates.md#Plot-populations-from-the-saved-propagators),
[shape a pulse](../user_guide/pulses.md), or
[build coupled models](../tutorials/coupled_models.md). The
[workflow](workflow.md) explains the definition, preparation and result boundaries.

## [Build and compose recipes](@id Build-and-compose-recipes)

The former coupled-transmon quickstart now lives in
[Build coupled models](../tutorials/coupled_models.md#Build-and-compose-recipes).
