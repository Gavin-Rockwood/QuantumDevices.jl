# # Transmon–resonator control
#
# We build a coupled transmon and resonator, calibrate transmon population transfer,
# and use a driven sideband to move an excitation into the resonator:
#
# $$|g,0\rangle\xrightarrow{\pi_{ge}}|e,0\rangle
# \xrightarrow{\pi_{ef}}|f,0\rangle\xrightarrow{\mathrm{sideband}}|g,1\rangle.$$
#
# The model uses Recipe, Control and physical gate evolution.
# Charge-driven sidebands are discussed
# in Huang et al., [Fast Sideband Control of a Weakly Coupled Multimode Bosonic
# Memory](https://arxiv.org/abs/2503.10623), Section III and Supplement S7.
# Normal docs builds execute only the waveform plot. To include calibration,
# population and Floquet figures, build with `DOCS_RUN_TUTORIALS=transmon_resonator_control` (see below).
# Historical fidelities are not reproduced as new results.
#
# Before starting: complete the [first rotation](../getting_started/quickstart.md),
# then read [gate preparation](../user_guide/gate_recipes.md) and
# [calibration](../user_guide/calibration.md).
#
# ## 1. Environment and execution
#
# Time is ns, energies and frequencies are GHz (`E/h`), and phase is radians.
# Built-in `evolve` and Floquet helpers apply the `2π` conversion once.
# To run the full numerical workflow explicitly:
#
# ```sh
# julia --project=docs docs/examples/tutorials/transmon_resonator_control.jl
# ```
#
# Invoking the source deliberately runs the full 100-dimensional workflow,
# including long trajectories, scans and calibrations. Documentation builds render
# this code without executing it; only the small waveform example runs by default.
# To execute this complete tutorial and capture its figures in the website:
#
# ```sh
# DOCS_RUN_TUTORIALS=transmon_resonator_control julia --startup-file=no --threads=4 --project=docs docs/make.jl
# ```
#
# Stop `docs:dev` first: draft mode skips execution and cannot use this flag.
# After the build, use `npm --prefix docs run docs:preview` to view the results.

using QuantumDevices, QuantumToolbox, CairoMakie
using OptimizationOptimJL
import Symbolics

# ## 2. Define the coupled device
#
# The transmon has $H_t=4E_C(n-n_g)^2-E_J\cos\varphi$, the resonator has
# $H_r=\nu_r a^\dagger a$, and $H_{int}=g n\,i(a-a^\dagger)$.
# The quadrature and sign of this interaction are part of the physical setup.
#
# ### Physical parameters and units
#
# `EC`, `EJ`, the resonator frequency and the coupling are in GHz (`E/h`).
# The offset charge `ng` is dimensionless; here it is zero.

EC = 0.10283303447280807
EJ = 26.96976142643705
resonator_frequency = 6.228083962082612
coupling = 0.026877206812551357

# ### Construct and register the components
#
# The transmon is constructed in a charge basis with charges −60 through 60:
# `2charge_cutoff + 1 = 121` basis states. We will retain only its lowest ten
# energy eigenstates in the coupled model. The resonator uses ten Fock states.
# Component construction declares the physics; `add_component!` registers each
# component with the device. Neither step builds numerical operators.

charge_cutoff = 60
transmon_levels = 10
resonator_levels = 10

transmon = make_transmon(:transmon, EC, EJ;
    dimension = 2charge_cutoff + 1, ng = 0.0)
resonator = make_resonator(:resonator;
    frequency = resonator_frequency, dimension = resonator_levels)

device = QuantumDevice(:transmon_resonator)
add_component!(device, transmon)
add_component!(device, resonator)

# ### Declare the interaction and retained states
#
# `n` and `a` are symbolic references to the transmon charge operator and
# resonator annihilation operator. The interaction couples transmon charge
# to the resonator quadrature $i(a-a^\dagger)$.

n = transmon.operators["charge"]
a = resonator.operators["a"]
g = Symbolics.variable(:charge_coupling)
interaction = Interaction(:coupling, g*n*(1im*(a-a')))

# `g` names a symbolic parameter; `parameters = Dict(g => coupling)` assigns its
# numerical value in GHz. The recipe records this interaction and the retained
# zero-based eigenstate indices without building the numerical model.
# Input order is `(transmon, resonator)` throughout this tutorial.

recipe = Recipe(device, [transmon, resonator];
    states = Dict(
        transmon => 0:(transmon_levels - 1),
        resonator => 0:(resonator_levels - 1),
    ),
    interactions = [interaction],
    parameters = Dict(g => coupling),
)

# ### Build the coupled model
#
# `build` generates the operators, projects onto the retained states and
# diagonalizes the coupled Hamiltonian. The retained space has dimension
# `10 × 10 = 100`.

model = build(device, recipe)
@assert length(model.spectrum) == 100

# ### Identify the transitions
#
# Tuple labels follow `(transmon, resonator)`. The transmon levels 0, 1 and 2
# are called g, e and f, so `(2, 0)` means f,0 and `(0, 1)` means g,1.
# With the interaction present, these label dressed eigenstates tracked from
# the corresponding uncoupled states, rather than exact product states.

ge_states = [(0, 0), (1, 0)]
ef_states = [(1, 0), (2, 0)]
sideband_states = [(2, 0), (0, 1)]

# Read the dressed energies in GHz and take their differences to obtain the
# positive transition frequencies used by the transmon drives.

E_g0 = model.energies((0, 0))
E_e0 = model.energies((1, 0))
E_f0 = model.energies((2, 0))
ge_frequency = abs(E_e0 - E_g0)
ef_frequency = abs(E_f0 - E_e0)

# Inspect label diagnostics and converge both the charge cutoff and retained
# levels before trusting quantitative results. A new `build(...;parameters=...)`
# recomputes the reference basis; a control varies coefficients in that fixed
# basis during one evolution.
#
# ## 3. Prepare the transmon π pulses
#
# ### Add a charge-drive term
#
# A microwave drive adds $A(t)n$ to the coupled Hamiltonian. `amplitude` names
# its coefficient; `Control` will supply its time dependence. The draft keeps
# this drive-specific idle value separate from the undriven recipe.

amplitude = Symbolics.variable(:microwave_amplitude)
drive_recipe = draft(recipe)
drive_recipe.overrides[amplitude] = 0.0
drive = Interaction(:charge_drive,
    amplitude*drive_recipe.inputs.transmon.operators.charge)
nothing #hide

# ### Choose the Gaussian envelope
#
# Both transitions use the same duration and width, with different trial
# amplitudes. This is a truncated Gaussian; its endpoints are not forced to zero.
#
# - `duration`: total pulse length in ns.
# - `sigma`: Gaussian width in ns; here one quarter of the duration.

qubit_duration = 92.96875
qubit_sigma = qubit_duration/4
shape = Gaussian(; duration = qubit_duration, sigma = qubit_sigma)
pulse_times = range(0, qubit_duration; length = 201)
nothing #hide

# Plot the envelopes before adding the rapid carrier oscillation. The two
# curves differ only in amplitude, in GHz.

control_figure = Figure(size = (720, 300))
control_axis = Axis(control_figure[1, 1];
    xlabel = "Time (ns)", ylabel = "Drive envelope (GHz)")
lines!(control_axis, pulse_times, 0.004573 .* shape.(pulse_times, qubit_duration);
    label = "g ↔ e trial")
lines!(control_axis, pulse_times, 0.00385 .* shape.(pulse_times, qubit_duration);
    label = "e ↔ f trial")
axislegend(control_axis; position = :lt)
control_figure

# cheap-docs-begin
# ```@example transmon_controls
# using QuantumDevices, CairoMakie
# T = 92.96875
# e = Gaussian(;duration=T,sigma=T/4)
# t = range(0,T;length=201)
# fig = Figure(size=(720,300))
# ax = Axis(fig[1,1];xlabel="Time (ns)",ylabel="Drive envelope (GHz)")
# lines!(ax,t,.004573 .* e.(t,T);label="g ↔ e trial")
# lines!(ax,t,.00385 .* e.(t,T);label="e ↔ f trial")
# axislegend(ax; position=:lt)
# fig
# ```
# cheap-docs-end
#
# ### Add the carrier and prepare the g ↔ e gate
#
# `Pulse` combines envelope, amplitude and carrier; `Control` connects that pulse
# to the Hamiltonian coefficient. `GateRecipe` records the full physical drive,
# and `build` prepares it for evolution.
#
# - The positional frequency is in GHz and uses a cosine carrier.
# - `amplitude = 0.004573`: trial charge-drive coefficient in GHz.
# - `phase = -pi/2`: makes that cosine a sine, preserving the drive convention.

ge_pulse = Pulse(shape, ge_frequency; amplitude = 0.004573, phase = -pi/2)
ge_control = Control(:drive, amplitude, ge_pulse)
ge_recipe = GateRecipe(drive_recipe; terms = [drive], controls = [ge_control])
ge_prepared = build(device, ge_recipe)
nothing #hide

# ### Evolve the ordered inputs
#
# `states` selects the two input columns, ordered g,0 then e,0. Both evolve in
# the full 100-dimensional retained space.
#
# - `saveat`: observation times in ns, independent of the solver's internal steps.
# - `abstol` and `reltol`: absolute and relative integration tolerances.
# - `energy_shift = :auto`: subtracts a scalar energy origin during integration
#   and restores its global phase in every saved propagator. The drift remains;
#   no interaction-frame inverse is applied.

evolution_options = (; abstol = 1e-8, reltol = 1e-8, energy_shift = :auto)
ge_trial = evolve(ge_prepared;
    states = ge_states, saveat = pulse_times, evolution_options...)
nothing #hide

# `gate_matrix` projects the evolved columns back onto the ordered pair without
# renormalizing. Entry `[2, 1]` is the g,0 → e,0 amplitude; its squared magnitude
# is the target population plotted below. Missing projected norm retains leakage.

ge_before = [
    abs2(gate_matrix(ge_trial; step = i).data[2, 1])
    for i in eachindex(ge_trial.times)
]
nothing #hide

# ### Define the population-exchange objective
#
# Average transfer in both directions and minimize one minus that average.
# Zero loss means complete exchange in this pair. The objective ignores relative
# phases, so small loss alone does not establish a coherent X gate. The target
# matrix records the desired exchange; this custom objective uses only `M`.

population_exchange_cost(target, M) = 1 - (abs2(M.data[2, 1]) + abs2(M.data[1, 2]))/2
x_target = ComplexF64[0 1; 1 0]
ge_trial_loss = population_exchange_cost(x_target, gate_matrix(ge_trial))
ge_trial_loss

# ### Select the amplitude and optimizer
#
# Only `drive/amplitude` varies. Frequency, phase, duration and Gaussian width
# stay fixed. Nelder–Mead uses the Optim backend loaded above; the explicit
# simplex coefficients set its initial search scale.

selectors = ["drive/amplitude"]
simplex = OptimizationOptimJL.Optim.AffineSimplexer(a = 0.0005, b = 0.0005)
algorithm = NelderMead(initial_simplex = simplex)
nothing #hide

# The problem captures the prepared gate, ordered inputs, objective and solver
# settings. `solve` searches for a candidate; it does not independently validate it.
#
# - `states`: the same input and projection order as the trial evolution.
# - `objective`: the population-exchange loss defined above.
# - `evolution_settings`: propagation settings reused for each evaluation.
# - `maxiters = 300`: optimizer iteration limit.
# - `g_abstol = 1e-8`: optimizer absolute convergence tolerance.

ge_problem = CalibrationProblem(ge_prepared, selectors, x_target;
    states = ge_states, objective = population_exchange_cost,
    evolution_settings = evolution_options)
nothing #hide

# Run the amplitude search, then reevaluate the candidate explicitly.
# `save_evolution = true` retains the validation evolution in the returned result.
# Read both the native return code and independently evaluated loss.

ge_fit = solve(ge_problem, algorithm; maxiters = 300, g_abstol = 1e-8)
ge_checked = validate_calibration(ge_fit; save_evolution = true)
(; retcode = ge_checked.solution.retcode, loss = ge_checked.validation.loss)

# ### Compare the trial and calibrated trajectories
#
# Evolve the validated candidate at the original observation times. The gray
# curve shows the trial pulse; the purple curve shows the fitted amplitude.
# Compare their final transfer as well as population motion during the pulse.

ge_after_history = evolve(ge_checked; saveat = pulse_times)
ge_after = [
    abs2(gate_matrix(ge_after_history; step = i).data[2, 1])
    for i in eachindex(ge_after_history.times)
]
nothing #hide

# Plot g,0 → e,0 target population for both amplitudes.

ge_figure = Figure(size = (720, 300))
ax = Axis(ge_figure[1, 1];
    xlabel = "Time (ns)", ylabel = "Target population", title = "Transmon g ↔ e")
lines!(ax, ge_trial.times, ge_before; label = "Trial", color = :gray)
lines!(ax, ge_after_history.times, ge_after; label = "Calibrated", color = :purple)
axislegend(ax; position = :lt)
ge_figure

# Inspect return code, validation loss and leakage before adopting
# `QuantumGate(:ge, ge_checked)`. Optimizer termination alone does not establish
# physical convergence or convergence with respect to the retained basis.
#
# ### Repeat for e ↔ f
#
# Reuse the charge term, envelope, objective, selected path and optimizer.
# Change the carrier to the dressed e ↔ f frequency and the trial amplitude
# to 0.00385 GHz, then prepare a separate physical gate.

ef_pulse = Pulse(shape, ef_frequency; amplitude = 0.00385, phase = -pi/2)
ef_control = Control(:drive, amplitude, ef_pulse)
ef_recipe = GateRecipe(drive_recipe; terms = [drive], controls = [ef_control])
ef_prepared = build(device, ef_recipe)
nothing #hide

# The input order is now e,0 then f,0, so `[2, 1]` measures e,0 → f,0 transfer.

ef_trial = evolve(ef_prepared;
    states = ef_states, saveat = pulse_times, evolution_options...)
ef_before = [
    abs2(gate_matrix(ef_trial; step = i).data[2, 1])
    for i in eachindex(ef_trial.times)
]
nothing #hide

# Capture this pair in its own problem, solve with the same settings, and
# reevaluate the candidate. Read the return code alongside the validation loss.

ef_problem = CalibrationProblem(ef_prepared, selectors, x_target;
    states = ef_states, objective = population_exchange_cost,
    evolution_settings = evolution_options)
nothing #hide

# This second fit changes only the e ↔ f pulse amplitude.

ef_fit = solve(ef_problem, algorithm; maxiters = 300, g_abstol = 1e-8)
ef_checked = validate_calibration(ef_fit)
(; retcode = ef_checked.solution.retcode, loss = ef_checked.validation.loss)

# Sample the fitted pulse on the same time grid for comparison.

ef_after_history = evolve(ef_checked; saveat = pulse_times)
ef_after = [
    abs2(gate_matrix(ef_after_history; step = i).data[2, 1])
    for i in eachindex(ef_after_history.times)
]
nothing #hide

# The final purple population measures the fitted e,0 → f,0 transfer; relative
# phase remains outside this objective.

ef_figure = Figure(size = (720, 300))
ax = Axis(ef_figure[1, 1];
    xlabel = "Time (ns)", ylabel = "Target population", title = "Transmon e ↔ f")
lines!(ax, ef_trial.times, ef_before; label = "Trial", color = :gray)
lines!(ax, ef_after_history.times, ef_after; label = "Calibrated", color = :purple)
axislegend(ax; position = :lt)
ef_figure

# ## 4. Locate the sideband and its Stark shift
#
# ### Bracket the periodic-drive resonance
#
# A periodic constant-amplitude charge drive reveals the Floquet avoided crossing
# between f,0 and g,1. The finite Gaussian pulse above is not a periodic drive.
# Start with 31 frequencies from −80 to +10 MHz relative to the undriven dressed
# transition, at a fixed drive amplitude of 0.735 GHz.

sideband_amplitude = 0.735
bare_frequency = abs(
    model.energies(sideband_states[2]) - model.energies(sideband_states[1]),
)
frequencies = bare_frequency .+ range(-0.08, 0.01; length = 31)
nothing #hide

# `find_resonance` tracks the two selected Floquet modes and fits their avoided
# crossing. It uses the cached charge operator in the coupled model.
#
# - `states`: ordered dressed states used to seed mode tracking.
# - `phase = -pi/2`: the same sine-drive convention as the pulses.
# - `evolution_settings`: tolerances for propagation over each drive period.

coarse_resonance = find_resonance(
    model, transmon.operators["charge"], sideband_amplitude, frequencies;
    states = sideband_states, phase = -pi/2,
    evolution_settings = (; abstol = 1e-10, reltol = 1e-10))
nothing #hide

# ### Refine around the fitted minimum
#
# Repeat the fit at 31 frequencies within ±5 MHz of the coarse center. The refined
# result supplies the carrier frequency for the finite pulse in the next section.

refined_frequencies = range(
    coarse_resonance.frequency - 0.005, coarse_resonance.frequency + 0.005;
    length = 31)
resonance = find_resonance(
    model, transmon.operators["charge"], sideband_amplitude, refined_frequencies;
    states = sideband_states, phase = -pi/2,
    evolution_settings = (; abstol = 1e-10, reltol = 1e-10))
nothing #hide

# ### Read the shift and inspect the fit
#
# The signed Stark shift is the driven resonance minus the undriven transition
# frequency. `stark_shift` reads the captured bare reference without another solve.
# Multiply GHz by 1000 to report MHz.

shift = stark_shift(resonance)
(; frequency_GHz = resonance.frequency, shift_GHz = shift, shift_MHz = 1000shift)

# Plot drive detuning in GHz relative to the undriven transition using
# `frequency_offset`; the taller figure gives each diagnostic panel room.
# Inspect residuals, mode tracking and competing crossings before interpreting
# the center or gap as an isolated two-state resonance.

resonance_figure, resonance_axes = plot_resonance(resonance;
    frequency_offset = bare_frequency, figure = (; size = (720, 720)),
    xlabel = "Drive detuning (GHz)")
resonance_figure

# The constant-drive estimate `1/(2*minimum_gap)` gives a starting swap time in
# ns. Finite ramps change the effective interaction time, so the next calculation
# fits the duration of the actual pulse. No historical numerical shift is assumed.
#
# ## 5. Calibrate the finite sideband plateau time
#
# ### Prepare the ramped pulse
#
# Start with a total duration of 205.054 ns and 10 ns sin² ramps at both ends.
# `RampedFlattop` fills the remaining time with a unit plateau. The pulse uses
# the refined resonance frequency and keeps amplitude and carrier phase fixed.
#
# - `duration`: total rise + plateau + fall time in ns.
# - The positional `10.`: default rise and fall times, each in ns.
# - `ramp = :sine_squared`: smooth sin² rise and fall shapes.

sideband_duration = 205.05411739244443
sideband_shape = RampedFlattop(10.; duration = sideband_duration, ramp = :sine_squared)
sb_pulse = Pulse(sideband_shape, resonance.frequency;
    amplitude = sideband_amplitude, phase = -pi/2)
sb_control = Control(:drive, amplitude, sb_pulse)
sb_recipe = GateRecipe(drive_recipe; terms = [drive], controls = [sb_control])
sb_prepared = build(device, sb_recipe)
nothing #hide

# Evolve f,0 and g,1 through the trial pulse, saving 1001 observation times.
# The projected `[2, 1]` population measures f,0 → g,1 transfer.

sb_times = range(0, sideband_duration; length = 1001)
sb_trial = evolve(sb_prepared;
    states = sideband_states, saveat = sb_times, evolution_options...)
sb_before = [
    abs2(gate_matrix(sb_trial; step = i).data[2, 1])
    for i in eachindex(sb_trial.times)
]
nothing #hide

# ### Link total duration to the plateau time
#
# Fit one independent coordinate, `sb_plateau_time`. Its initial value subtracts
# both ramps from the total duration. The links enforce
# `total duration = plateau time + 20 ns` while keeping each ramp at 10 ns.
# These calibration links belong to the problem, separate from the physical recipe.

sb_plateau_time = Symbolics.variable(:sb_plateau_time)
sb_links = Dict(
    "drive/duration" => sb_plateau_time + 20.,
    "drive/envelope/rise_time" => 10.,
    "drive/envelope/fall_time" => 10.,
)
nothing #hide

# - `variables`: independent fit coordinate and its starting value in ns.
# - `links`: expressions assigning physical pulse paths from that coordinate.
# - `states`, `objective`, `evolution_settings`: the same population-exchange
#   contract, now applied to f,0 and g,1.

sb_problem = CalibrationProblem(sb_prepared, x_target;
    variables = [sb_plateau_time => sideband_duration - 20.], links = sb_links,
    states = sideband_states, objective = population_exchange_cost,
    evolution_settings = evolution_options)
nothing #hide

# Solve with the existing optimizer and limits, then independently reevaluate.
# Check the return code and loss before accepting the fitted duration.

sb_fit = solve(sb_problem, algorithm; maxiters = 300, g_abstol = 1e-8)
sb_checked = validate_calibration(sb_fit)
(; retcode = sb_checked.solution.retcode, loss = sb_checked.validation.loss)

# ### Compare transfer through the finite pulses
#
# The fitted duration changes the observation interval, so sample 1001 points
# across the candidate's full duration. Population may leave the undriven pair
# during the plateau and return during ramp-down; inspect the endpoint as well
# as the intermediate motion.

sb_after_times = range(0, sb_checked.recipe.duration; length = 1001)
sb_after_history = evolve(sb_checked; saveat = sb_after_times)
sb_after = [
    abs2(gate_matrix(sb_after_history; step = i).data[2, 1])
    for i in eachindex(sb_after_history.times)
]
nothing #hide

# Gray and purple show the original and fitted plateau times. This objective
# averages both transfer directions but the plot displays only f,0 → g,1.

sb_figure = Figure(size = (720, 300))
ax = Axis(sb_figure[1, 1];
    xlabel = "Time (ns)", ylabel = "Target population", title = "Sideband f,0 ↔ g,1")
lines!(ax, sb_trial.times, sb_before; label = "Trial", color = :gray)
lines!(ax, sb_after_history.times, sb_after; label = "Calibrated", color = :purple)
axislegend(ax; position = :lt)
sb_figure

# ### Capture an accepted gate
#
# After inspecting the status, validation loss and population plot, capture the
# candidate as a working `QuantumGate`. This adoption step does not rerun the fit.

sideband_gate = QuantumGate(:sideband, sb_checked)
nothing #hide

# These targets act on ordered dressed pairs, not the entire Hilbert space.
# Report projected loss and missing column norm separately. Relative phases are
# unconstrained, and the closed-system model omits decoherence and experimental
# preparation/readout errors.
# Keep accepted QuantumGate results with the device using the
# [persistence workflow](../user_guide/persistence.md); captured calibration
# settings and physical context make later replay explicit.
