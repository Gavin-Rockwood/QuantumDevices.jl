# Installation and core concepts

To use the development branch in another Julia environment, add the
unregistered SymbolicQuantumTheory dependency first.

```julia
using Pkg
Pkg.add(url="https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.jl.git",
        rev="5229fc0b0422605c2f4c9ba266fb7e37d1d8626e")
Pkg.add(url="https://github.com/Gavin-Rockwood/QuantumDevices.jl", rev="dev")
```

The project file in a local checkout already pins the backend revision.
Activate the checkout and instantiate it directly.

```sh
julia --project=.
```

```julia
using Pkg
Pkg.instantiate()
using QuantumDevices
```

The package requires Julia 1.11 or newer in the Julia 1.x series. CI tests Julia
1.11 and the current Julia release. Dependency resolution selects compatible
package versions.
Use one project environment consistently when running scripts and notebooks.

## From a physical question to a result

Start with [one controlled qubit rotation](quickstart.md): define a model and a
pulse, prepare the Hamiltonian, then inspect population transfer and gate quality.
You can later add coupled components or fit pulse parameters with the same
workflow. All public names live in `QuantumDevices`; import QuantumToolbox
explicitly when using its operators or kets.

| Object | Role in your calculation |
| --- | --- |
| `QuantumDevice` | Physical components and editable registries of definitions |
| `Recipe` | Definition of the model construction and retained states |
| `RawRecipe` | Reusable callable recipe declared with `@model_recipe` |
| `PreparedRecipe` | Recipe with physical component roles and keyword values bound |
| `BakedRecipe` | Captured model construction with reusable projection frames |
| `NumericalModel` | Built numerical Hamiltonian, operators and states |
| `GateRecipe` | Physical controls and driven terms applied to a model definition |
| `PreparedGate` | Captured numerical reference model, controls and parameter values |
| `GateEvolution` | Recorded evolution for inspecting populations and gate matrices |
| `CalibrationResult` | Fitted candidate and optimizer outcome, requiring validation |

A definition records what to calculate; building performs numerical construction;
evolving produces a result. See [the workflow](workflow.md) for these transitions.

## Units and labels

Hamiltonians and energy parameters use frequency units, `E/h`, in **cycles per
time** (GHz for time in ns). Pass frequency values directly to constructors.
`make_hamiltonian` preserves them by default; built-in `evolve` supplies the `2π`
conversion. For direct QuantumToolbox evolution, use `make_hamiltonian(...; scalar=2pi)`.
Carrier frequencies use cycles per time and phases use radians. See [conventions](../explanations/conventions.md).

For automatic component inputs, tensor order follows component order; explicit
grouped inputs precede uncovered components. Dressed-state labels are tuples of
zero-based local **energy levels**, while Julia array indices are one-based.
These labels need not match a qubit's computational basis indices.

Continue with the [quickstart](quickstart.md). The Usage Guide follows
[symbolics](../user_guide/symbolics.md), [components](../user_guide/components.md),
[recipes](../user_guide/recipes.md) and [numerical models](../user_guide/models.md),
then [gates](../user_guide/gates.md), [devices](../user_guide/devices.md),
[analysis tools](../user_guide/analysis_tools.md) and
[saving and loading](../user_guide/persistence.md).
