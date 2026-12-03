# Symbolics and evaluation

Start with [symbols and parameters](../user_guide/symbolics.md).

Scalar variables and expressions use Symbolics.jl directly. Quantum expressions
retain their owner-aware noncommutative operator references.

```@docs
component_parameters
component_operators
Interaction
Sym
OperatorRef
op
val
evaluate
latex
```

## Hamiltonian access and compilation

```@docs
make_hamiltonian
get_hamiltonian
```
