# # Tunable coupler control
#
# Two flux-tunable transmons exchange an excitation through a third transmon:
#
# $$|1,0,0\rangle\longleftrightarrow|0,1,0\rangle.$$
#
# Follow the stages in order:
#
# - Plot the flux controls.
# - Simulate and fit excitation transfer.
# - Inspect the full computational subspace.
#
# A high exchange probability does not
# establish a coherent SWAP: relative phases and the two-excitation sector matter.
#
# Before starting: complete the [first rotation](../getting_started/quickstart.md),
# then read [gate preparation](../user_guide/gate_recipes.md) and
# [calibration](../user_guide/calibration.md).
#
# ## 1. Environment
#
# Run this full source deliberately: it builds the original model and performs
# calibrations, which can take several minutes. A documentation build renders
# the code but executes only the small waveform plot below by default.
# To capture all population and calibration figures in the website, stop
# `docs:dev` and run:
#
# ```sh
# DOCS_RUN_TUTORIALS=tunable_coupler_control julia --startup-file=no --threads=4 --project=docs docs/make.jl
# npm --prefix docs run docs:preview
# ```
#
# Draft mode skips execution and cannot be combined with this flag.
#
# ```sh
# julia --project=docs docs/examples/tutorials/tunable_coupler_control.jl
# ```
#
# Units:
#
# - Time: ns.
# - Energies: GHz (`E/h`).
# - Flux: Φext/Φ₀; phase: radians.
#
# `evolve` applies `2π` once; do not multiply its Hamiltonian a second time.

using QuantumDevices, QuantumToolbox, CairoMakie
using OptimizationOptimJL
import Symbolics

# ## 2. Build the coupled model
#
# Each symmetric split transmon has effective Josephson energy
# $E_J(\phi)=E_{J,max}|\cos(\pi\phi)|$. The current constructor accepts the
# total EJmax and asymmetry `d=0`, rather than two equal junction energies.

# ### Set the charging and Josephson energies
#
# All energies below are in GHz. `EC1c`, `EC2c` and `EC12` are circuit
# charging-energy scales; the interaction coefficients are derived below.

EC1, EC2, ECc = 0.198, 0.18, 0.097
EJ1, EJ2, EJc = 11.143, 11.15, 33.528
EC1c, EC2c, EC12 = 4.3, 4.5, 161.4
nothing #hide

# ### Construct and register the components
#
# Each transmon uses charges −60 through 60, or 121 construction states.
# Component construction declares the physics; registration associates it with
# the device. Numerical construction happens later, at `build`.

charge_cutoff = 60
retained_levels = 3
q1 = make_flux_tunable_transmon(:q1, EC1, EJ1;
    dimension = 2charge_cutoff + 1, d = 0., flux = 0.)
q2 = make_flux_tunable_transmon(:q2, EC2, EJ2;
    dimension = 2charge_cutoff + 1, d = 0., flux = 0.)
coupler = make_flux_tunable_transmon(:c, ECc, EJc;
    dimension = 2charge_cutoff + 1, d = 0., flux = 0.)

device = QuantumDevice(:tunable_coupler)
add_component!(device, q1)
add_component!(device, q2)
add_component!(device, coupler)
nothing #hide

# ### Declare the capacitive couplings
#
# The symbolic charge operators identify which components interact. Preserve
# the circuit's signs and convert its charging-energy scales to coefficients:
#
# $$g_{1c}=8E_{C1}E_{Cc}/E_{C1c},\quad g_{2c}=8E_{C2}E_{Cc}/E_{C2c},$$
# $$g_{12}=8E_{C1}E_{C2}(1/E_{C12}+E_{Cc}/(E_{C1c}E_{C2c})).$$

Symbolics.@variables g1c g2c g12
η = EC12*ECc/(EC1c*EC2c)
coupling_parameters = Dict(
    g1c => 8EC1*ECc/EC1c,
    g2c => 8EC2*ECc/EC2c,
    g12 => 8(1 + η)*EC1*EC2/EC12,
)
n1 = q1.operators["charge"]
n2 = q2.operators["charge"]
nc = coupler.operators["charge"]
interactions = [
    Interaction(:q1_coupler, g1c*n1*nc),
    Interaction(:q2_coupler, g2c*n2*nc),
    Interaction(:q1_q2, g12*n1*n2),
]
nothing #hide

# ### Retain three levels per component and build
#
# `Recipe` records the interactions, numerical coefficients and retained
# zero-based eigenstate indices. Input order is `(q1, q2, coupler)` throughout.
# `build` generates operators and diagonalizes the coupled 3 × 3 × 3 space.

recipe = Recipe(device, [q1, q2, coupler];
    states = Dict(
        q1 => 0:(retained_levels - 1),
        q2 => 0:(retained_levels - 1),
        coupler => 0:(retained_levels - 1),
    ),
    interactions = interactions,
    parameters = coupling_parameters,
)
model = build(device, recipe)
@assert length(model.spectrum) == retained_levels^3
nothing #hide

# `(1, 0, 0)` and `(0, 1, 0)` label dressed idle states connected to a single
# excitation in q1 or q2, respectively. The coupler is in its ground state in both labels.
# Increase both charge cutoff and retained levels before quantitative use.

exchange_states = [(1, 0, 0), (0, 1, 0)]
nothing #hide

# ## 3. Define and inspect the flux pulse
#
# ### Choose the envelopes and timing
#
# The q1 excursion lowers its frequency; the coupler excursion changes mediated
# coupling. `RampedFlattop` supplies rise, plateau and fall segments. Its positional
# argument sets both ramp times; `duration` is the total length, in ns.
# The coupler starts one ramp later and finishes one ramp earlier than q1.

pulse_duration = 28.135660302912168
ramp_time = 1.8727503955158111
q1_flux = Pulse(RampedFlattop(ramp_time; duration = pulse_duration);
    amplitude = 0.130, offset = 0.)
coupler_flux = Pulse(
    RampedFlattop(ramp_time; duration = pulse_duration - 2ramp_time);
    amplitude = 0.385, offset = 0., delay = ramp_time)
nothing #hide

# ### Connect the pulses to flux parameters
#
# Each absolute `Control` replaces one physical flux coefficient with its pulse
# value. Here both idle fluxes are zero, matching the numeric pulse offsets.
# `GateRecipe` combines the idle model and controls; `build` captures the
# reference basis and prepares the time-dependent Hamiltonian for evolution.
# `check_endpoints` verifies that the controls return to the idle operating point.

flux1 = q1.variables["flux"]
fluxc = coupler.variables["flux"]
q1_control = Control(:q1_flux, flux1, q1_flux; relative = false)
coupler_control = Control(:coupler_flux, fluxc, coupler_flux; relative = false)
exchange_recipe = GateRecipe(recipe; controls = [q1_control, coupler_control])
prepared = build(device, exchange_recipe)
@assert check_endpoints(prepared; atol = 1e-14)
nothing #hide

# ### Plot the trial controls
#
# Sample 201 times across the full gate. Flux is dimensionless in units of Φ₀;
# the delayed coupler pulse is zero outside its own window.

times = range(0, pulse_duration; length = 201)
flux_figure = Figure(size = (720, 300))
ax = Axis(flux_figure[1, 1];
    xlabel = "Time (ns)", ylabel = "Flux (Φ₀)", title = "Trial exchange controls")
lines!(ax, times, q1_flux.(times); label = "Qubit 1", color = :royalblue)
lines!(ax, times, coupler_flux.(times); label = "Coupler", color = :purple)
axislegend(ax; position = :lt)
flux_figure

# cheap-docs-begin
# The plot is also generated cheaply during documentation builds, without building
# the model or evolving the gate:
#
# ```@example coupler_controls
# using QuantumDevices, CairoMakie
# T = 28.135660302912168
# r = 1.8727503955158111
# q = Pulse(RampedFlattop(r;duration=T);amplitude=.130)
# c = Pulse(RampedFlattop(r;duration=T-2r);amplitude=.385,delay=r)
# t = range(0,T;length=201)
# fig = Figure(size=(720,300))
# ax = Axis(fig[1,1];xlabel="Time (ns)",ylabel="Flux (Φ₀)",title="Original trial controls")
# lines!(ax,t,q.(t);label="Qubit 1",color=:royalblue)
# lines!(ax,t,c.(t);label="Coupler",color=:purple)
# axislegend(ax; position=:lt)
# fig
# ```
# cheap-docs-end
#
# ## 4. Simulate transfer and preserve leakage
#
# ### Evolve the ordered exchange pair
#
# `states` selects input columns in the order q1 excited, then q2 excited.
# Both columns still evolve in the full 27-dimensional retained model.
#
# - `saveat`: observation times in ns, independent of internal solver steps.
# - `abstol`, `reltol`: absolute and relative integration tolerances.
# - `energy_shift = :auto`: subtracts a scalar energy origin during integration
#   and restores its global phase in saved propagators. The physical drift remains.

evolution_options = (; abstol = 1e-8, reltol = 1e-8, energy_shift = :auto)
trial = evolve(prepared;
    states = exchange_states, saveat = times, evolution_options...)
nothing #hide

# ### Project onto the exchange pair
#
# `gate_matrix` projects back onto the ordered pair without renormalizing.
# Entry `[2, 1]` is the amplitude for q1 → q2 excitation transfer. Missing
# projected column norm remains visible as population outside this pair.

transfer_before = [
    abs2(gate_matrix(trial; step = i).data[2, 1])
    for i in eachindex(trial.times)
]
trial_matrix = gate_matrix(trial)
trial_matrix.data

# ### Define the population objective
#
# Minimize one minus mean transfer in both directions. The target matrix records
# the intended exchange; this custom objective uses only `M`. Relative phases
# are unconstrained, so low population loss alone does not establish a coherent gate.

population_loss(target, M) = 1 - (abs2(M.data[2, 1]) + abs2(M.data[1, 2]))/2
x_target = ComplexF64[0 1; 1 0]
trial_transfer = 1 - population_loss(x_target, trial_matrix)
trial_transfer

# ## 5. Calibrate the two flux amplitudes
#
# ### Select the amplitudes and optimizer
#
# Only these two paths vary. Duration, ramp times, delays and idle model stay
# fixed. Nelder–Mead uses the Optim backend loaded above; the explicit simplex
# coefficients set the original nearby initial search scale.

selectors = ["q1_flux/amplitude", "coupler_flux/amplitude"]
simplex = OptimizationOptimJL.Optim.AffineSimplexer(a = 0.001, b = 0.001)
algorithm = NelderMead(initial_simplex = simplex)
nothing #hide

# The problem captures the prepared gate, exchange-state order, population
# objective and propagation settings used for every candidate evaluation.

problem = CalibrationProblem(prepared, selectors, x_target;
    states = exchange_states, objective = population_loss,
    evolution_settings = evolution_options)
nothing #hide

# ### Fit and independently validate the candidate
#
# `maxiters = 100` limits the optimizer iterations; `g_abstol = 1e-8` sets its
# absolute convergence tolerance. `solve` returns a candidate and native optimizer
# solution. `validate_calibration` reevaluates that candidate; inspect both outputs.

fit = solve(problem, algorithm; maxiters = 100, g_abstol = 1e-8)
checked = validate_calibration(fit)
(; retcode = checked.solution.retcode, loss = checked.validation.loss)

# ### Compare trial and calibrated transfer
#
# Replay the validated candidate at the same observation times. The plotted
# population shows q1 → q2 transfer; the objective averages both directions.

calibrated_history = evolve(checked; saveat = times)
transfer_after = [
    abs2(gate_matrix(calibrated_history; step = i).data[2, 1])
    for i in eachindex(calibrated_history.times)
]
nothing #hide

# Gray and purple show the initial and fitted amplitudes. Inspect endpoint
# transfer as well as the population motion during the pulse.

transfer_figure = Figure(size = (720, 300))
ax = Axis(transfer_figure[1, 1];
    xlabel = "Time (ns)", ylabel = "Target population", title = "Coupler exchange")
lines!(ax, trial.times, transfer_before; label = "Trial", color = :gray)
lines!(ax, calibrated_history.times, transfer_after; label = "Calibrated", color = :purple)
axislegend(ax; position = :lt)
transfer_figure

# Validate cutoff/solver convergence and inspect the return code before accepting
# the result. Optimizer convergence and physical gate quality are separate checks.
#
# ### Check the full computational action
#
# The shortened two-qubit order is $|00\rangle$, $|01\rangle$, $|10\rangle$,
# $|11\rangle$, with the coupler in its ground state. In the full `(q1, q2, coupler)`
# labels these are `(0, 0, 0)`, `(0, 1, 0)`, `(1, 0, 0)` and `(1, 1, 0)`.
# Replay the candidate with all four input columns to inspect amplitudes and phases.

computational = [(0, 0, 0), (0, 1, 0), (1, 0, 0), (1, 1, 0)]
computational_history = evolve(checked; states = computational)
M = gate_matrix(computational_history)
M.data

# Compare to a coherent SWAP and report missing norm for each input column in
# the same order. Leakage measures population outside all four computational
# states; it is not removed by normalization of the projected matrix.

swap_target = ComplexF64[1 0 0 0; 0 0 1 0; 0 1 0 0; 0 0 0 1]
coherent_swap_loss = gate_infidelity(swap_target, M)
leakage = 1 .- vec(sum(abs2, M.data; dims = 1))
(; coherent_swap_loss, leakage)

# Population fitting need not produce a coherent SWAP. Relative phases and the
# action on $|11\rangle$ remain unconstrained by the two-input population objective.
# Evolution keeps physical lab phases; no interaction-frame inverse or virtual-Z
# correction is silently applied.
#
# ## 6. Add microwave control
#
# ### Declare a charge-drive coefficient
#
# A charge drive adds $A(t)n_1$ rather than replacing a flux variable. Use a draft
# to add the drive-specific idle coefficient without changing the exchange recipe.
# The carrier frequency is the dressed q1 transition with q2 and the coupler in
# their ground states, in GHz.

q1_frequency = abs(model.energies((1, 0, 0)) - model.energies((0, 0, 0)))
drive_amplitude = Symbolics.variable(:microwave_amplitude)
microwave_model = draft(recipe)
microwave_model.overrides[drive_amplitude] = 0.
microwave_term = Interaction(:q1_drive,
    drive_amplitude*microwave_model.inputs.q1.operators.charge)
nothing #hide

# ### Prepare the trial π/2 pulse
#
# `SineSquared` supplies a smooth envelope of the specified duration in ns.
# The positional carrier frequency is in GHz. The original phase is shifted by
# −π/2 to express its sine carrier with the current cosine convention; amplitude
# is the charge-drive coefficient in GHz.

microwave = Pulse(SineSquared(; duration = 9.027992059968785), q1_frequency;
    amplitude = 0.024775449345990953, phase = 1.5501484428191823 - pi/2)
microwave_control = Control(:drive, drive_amplitude, microwave)
microwave_recipe = GateRecipe(microwave_model;
    terms = [microwave_term], controls = [microwave_control])
microwave_prepared = build(device, microwave_recipe)
nothing #hide

# This prepares a starting pulse; it does not establish a calibrated π/2 gate.
# Calibrate on both spectator states when targeting a single-qubit gate across
# the two-qubit computational space.
# Store an accepted exchange result as `QuantumGate(:exchange, checked)` only
# after inspecting its validation. The [persistence guide](../user_guide/persistence.md)
# explains device-owned gates and portable captured physical context. These
# simulations omit decoherence, preparation errors and measurement errors.
