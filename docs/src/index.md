QuantumDevices.jl models controlled quantum devices in Julia, from symbolic
Hamiltonians to numerical evolution and calibrated gates. It uses QuantumToolbox
for quantum operators and evolution, and SciML for optimization.

Start with [installation and concepts](getting_started/overview.md), then run
[your first qubit rotation](getting_started/quickstart.md). In a small two-level
example you will build a controlled Hamiltonian, transfer population and check
coherent gate quality. If you already know the workflow, use the
[API reference](resources/api.md) to find exact contracts.

Next, [build a coupled model](tutorials/coupled_models.md) or use the Usage Guide
to [shape pulses](user_guide/pulses.md), [inspect evolution](user_guide/gates.md)
and [fit controls](user_guide/calibration.md). The
[transmon–resonator](tutorials/transmon_resonator_control.md) and
[tunable-coupler](tutorials/tunable_coupler_control.md) tutorials develop larger
physical workflows. Their full numerical runs are opt-in; normal documentation
builds use small illustrations rather than expensive calibrations.

The Usage Guide covers [symbolics](user_guide/symbolics.md),
[components](user_guide/components.md), [recipes](user_guide/recipes.md),
[Recipes with Macros](user_guide/recipes_with_macros.md),
[numerical models](user_guide/models.md), [gates](user_guide/gates.md),
[devices](user_guide/devices.md), [analysis tools](user_guide/analysis_tools.md)
and [saving and loading](user_guide/persistence.md).
