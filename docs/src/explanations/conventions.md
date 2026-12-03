# Physical and numerical conventions

Use these conventions when interpreting a [first rotation](../getting_started/quickstart.md),
a coupled-model spectrum or a projected gate. They fix units, coordinates and
what the reported gate loss measures.

## [Hamiltonian units](@id Hamiltonian-units)

All Hamiltonians and dimensional energy parameters use frequency units, `E/h`,
in **cycles per unit time**, not angular frequency. With time in ns, use GHz.
The evolution convention is

```math
\frac{d}{dt}|\psi\rangle=-2\pi iH(t)|\psi\rangle.
```

- Pass frequency-unit energies directly to constructors and gate coefficients.
- `make_hamiltonian` preserves those units, including dressed eigenvalues.
- Built-in `evolve` supplies `2π` internally.
- Direct QuantumToolbox `sesolve`/`mesolve` calls need exactly one conversion:
  use `make_hamiltonian(...; scalar=2pi)` or supply `2π * H` yourself.

`make_qubit(name, ν)` uses `H=ν Z/2`; its splitting is `|ν|` in cycles per time.
The first Pauli basis vector has Z eigenvalue +1. For positive `ν`, it is
not the lower-energy state. Energy-level product labels are determined by local
energy ordering and must not be substituted for computational basis indices.

- `Pulse(shape, f; phase=0)` mixes I+iQ as
  `I*cos(2π*f*t+phase)-Q*sin(2π*f*t+phase)`. Frequency is cycles/time; phase is radians.
- The default carrier clock is pulse-local time.
- `SineSquared(; duration=T)` is one envelope lobe over T.
- Flux-tunable transmon `phi` is flux divided by the flux quantum; `ng` uses the
  constructor's Cooper-pair convention.

## [Tensor and frame conventions](@id Tensor-and-frame-conventions)

- Automatic components `[a, b]` give tensor order `a ⊗ b`. Explicit grouped inputs
  precede uncovered components; use the actual model input order.
- Targets and initial states must share that order and the retained dimensions.
- No rotating frame or rotating-wave approximation is automatic. `find_resonance`
  analyzes a drive; it does not change the gate evolution frame.
- Drive amplitude multiplies its specified operator. A Rabi frequency additionally
  depends on that operator's normalization.

See [projection and bases](projection.md) before replacing energy labels with
coordinate indices, or [state tracking](state_tracking.md) before comparing rebuilt
models with changing retained bases.

## [Gate metrics](@id Gate-metrics)

For target and realized unitaries on a d-dimensional retained space,

```math
1-F_{\mathrm{pro}}=1-\frac{|\operatorname{Tr}(U_{\mathrm{target}}^\dagger U)|^2}{d^2},
\qquad
1-F_{\mathrm{avg}}=\frac{d}{d+1}(1-F_{\mathrm{pro}}).
```

The current `gate_infidelity(T,M)` uses the leakage-sensitive average loss

```math
1-\frac{\operatorname{Tr}(M^\dagger M)+|\operatorname{Tr}(T^\dagger M)|^2}{d(d+1)}.
```

- T is unitary; M may contain leakage. Specify the input/output state order.
- Missing projected-column norm measures leakage; columns are never renormalized.
- Relative phases count. A common global phase cancels.
- `gate_matrix` keeps physical phases; `idle_phases` reports reference idle phases
  without applying compensation. No interaction-frame or virtual-Z correction is automatic.
- These are closed-system scores, not dissipative-channel fidelities.

Population transfer for one input alone does not establish a coherent gate.
See [evolution and superposition measurements](../user_guide/gates.md).

## [Numerical limits](@id Numerical-limits)

Check these independently:

- Local construction/charge cutoff and retained-state count.
- State-tracking sample density and label stability.
- Evolution solver tolerances and pulse boundaries.

Passing one check does not establish the others. Tracking continuity diagnostics
are not physical uncertainty estimates.
