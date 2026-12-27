# Gate calibration

Fit pulse parameters against an ordered target matrix, then validate the candidate.
Start with [gate preparation](gate_recipes.md) and
[evolution](gates.md); the setup below isolates one amplitude for the
[quickstart's X rotation](../getting_started/quickstart.md).

## Start with a small physical problem

```@example calibration_setup
using QuantumDevices
import Symbolics
device = QuantumDevice(:fit_rotation)
q = add_component!(device,make_qubit(:q;frequency=0.))
recipe = Recipe(device,[q])
A = Symbolics.variable(:drive_amplitude)
gate_model = draft(recipe)
gate_model.overrides[A] = 0.
term = Interaction(:drive,A*gate_model.inputs.q.operators.x)
trial = GateRecipe(gate_model;terms=[term],controls=[
    Control(:drive,A,Pulse(Constant(;duration=1.);amplitude=.20))])
prepared = build(device,trial)
target = ComplexF64[0 1;1 0]
problem = CalibrationProblem(prepared,["drive/amplitude"],target;
    states=[(0,),(1,)],lb=[.1],ub=[.4],
    evolution_settings=(;abstol=1e-9,reltol=1e-9))
problem.paths
```

The output selects `drive/amplitude`. With `H=A X` in GHz and duration 1 ns,
the ideal amplitude is 0.25. Construction is cheap; the following continuation
runs the optimizer and validation explicitly, outside documentation execution:

Continue from `prepared` and `target` in the complete `calibration_setup`
example above, running these cells in order. Cell 1 restates the same problem;
cell 2 uses the default bound-aware NLopt Nelder–Mead optimizer.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Capture the bounded amplitude problem</h3>
```

```julia
problem = CalibrationProblem(
    prepared,
    ["drive/amplitude"],
    target;
    states=[(0,), (1,)],
    lb=[.1], ub=[.4],
    evolution_settings=(;
        abstol=1e-9,
        reltol=1e-9))
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>2. Solve and inspect native status</h3>
```

```julia
result = solve(problem;
    maxiters=60)
result.solution.retcode
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>3. Validate and inspect the physical loss</h3>
```

```julia
checked =
    validate_calibration(
        result;
        save_evolution=true)
checked.validation.loss
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>4. Adopt the inspected candidate</h3>
```

```julia
accepted = QuantumGate(
    :X, checked)
```

```@raw html
</section>
```

```@raw html
</div>
```


Inspect the native return code and validation loss before adopting a candidate.
A solved candidate alone does not establish a successful or converged fit.
Adoption can reject an unsuccessful native status; validation returns a new
result and preserves the native solution.


`solve` is the re-exported SciMLBase function. It returns a `CalibrationResult`
with a concrete `.recipe` and untouched native `.solution`; capturing the result
runs no extra evolution or model build.

Relevant keywords:

- `states`: ordered target inputs, specified on the problem, not in evolution settings.
- `lb=nothing`, `ub=nothing`: coordinate bounds; the example uses `[.1, .4]`.
- `evolution_settings=(;)`: ODE options and physical evolution choices.
- `objective=gate_infidelity`: leakage-sensitive physical loss; see below.
- `maxiters=60` in the shown solve: for default NLopt, maximum objective
  evaluations, not simplex iterations.

Inspect the captured result:

- `coordinates`, owned `fitted_values`: optimizer order and accepted values.
- `paths`: affected physical fields; `states`, `target`: the fixed matrix order.
- `state_keys`: complete occupation labels where proven by reference tracking;
  explicit ket/mixed selections use `nothing`, retaining the original selection
  in `provenance.original_states`.
- `solution.retcode`, `solution.objective`: native optimizer status/objective,
  distinct from validation. `virtual_z=nothing`: no phase correction is fitted.

## One calibration per working gate

This continuation contrasts the captured candidate with the current working gate:

```julia
gate = QuantumGate(:X, result)
gate.calibration === result
replay = evolve(gate.calibration)  # captured candidate and evolution settings
working = evolve(device, gate)    # current editable gate.recipe
```

- `QuantumGate(name, recipe)` is uncalibrated (`calibration=nothing`). Adopting
  a result copies its working recipe independently of the snapshot.
- Unsuccessful/MaxIters candidates with valid pulse values remain inspectable.
  Adoption requires `allow_unsuccessful=true`; constructors neither validate nor
  change native status.
- One gate holds one calibration, without named/latest selection APIs.
  `evolve(result)` replays captured settings/inputs; explicit keywords override them.
- Current working definitions use `evolve(device, gate)`; there is no device-free
  `evolve(gate)` shortcut. See [working ownership](gate_ownership.md).

## Explicit validation

Continue from `result` to reevaluate with tighter ODE tolerances:

```julia
checked = validate_calibration(result;
    evolution_settings=(; abstol=1e-11, reltol=1e-11), save_evolution=true)
checked.validation.loss
checked.validation.evolution
@assert checked.solution === result.solution
@assert result.validation === nothing
```

Validation runs one evolution against the captured objective/target/state order,
returning a new result. It preserves the native solution and original result.

- `.validation` holds validation settings, loss and optional saved evolution.
- Validation changes no replay defaults and certifies no arbitrary nonlinear
  backend constraints; constructors and calibration box feasibility still apply.
- Raw access: `solve(problem.problem, algorithm; ...)`, then capture with
  `CalibrationResult(problem, raw)` while preserving `solution === raw`.
- Invalid/nonfinite/out-of-box native values throw on capture.
  `calibrated_recipe(problem, values)` supports explicit raw parameter studies.

## Optimizer choice

- Default `solve(problem; ...)` uses NLopt `LN_NELDERMEAD`, directly respecting
  box bounds without coordinate transforms. Only `using QuantumDevices` is needed.
- `solve(problem, algorithm; ...)` uses an explicitly loaded compatible SciML
  backend, retaining its own keyword semantics, native results and callbacks.
- Bounds and general constraints differ; choose a constrained backend when needed.
  There is no public `calibrate` helper or backend registration API.

## Native optimization backends

Advanced illustration: supply the existing `prepared`/`target`, selected `paths`,
matching `lower`/`upper` vectors and a valid objective derivative `gradient!`.
Load the chosen solver package before using its algorithm:

```julia
import OptimizationOptimJL
problem = CalibrationProblem(prepared, paths, target;
    function_kwargs=(; grad=gradient!), lb=lower, ub=upper,
    evolution_settings=(; abstol=1e-8, reltol=1e-8, remove_vacuum=true))
result = solve(problem,
    OptimizationOptimJL.Fminbox(OptimizationOptimJL.LBFGS()); maxiters=30)
```

- `adtype=SciMLBase.NoAD()`, `function_kwargs=(;)`: build a native
  `OptimizationFunction`. Hooks such as `grad`, `hess`, `hv`, `fg`, `cons`,
  `cons_j` keep native signatures; `gradient!(g,x,p)` differentiates this objective.
- `lcons/ucons`: native problem-construction options. Callbacks, iteration limits
  and backend solve options belong on `solve`.
- Optional `ADTypes.AutoFiniteDiff(; absstep=1e-5, relstep=1e-5)` needs ADTypes,
  FiniteDiff and the OptimizationBase extension in the user's environment.
- No differentiation fallback makes the complex QobjEvo/ODE/recipe pipeline
  universally compatible with dual numbers or reverse-mode AD.
- Raw probes can cross box bounds without clipping if physically valid.
  Recipe/result construction still enforces bounds; invalid geometry/nonfinite
  values throw. Keep finite differences inside physical domains and above ODE error.

## Physical objective and energy origin

For a unitary target `T` and projected physical propagator `M` in the same order,
the default loss is:

```math
1-\frac{\operatorname{tr}(M^\dagger M)+|\operatorname{tr}(T^\dagger M)|^2}{d(d+1)}.
```

- Columns retain leakage without renormalization. Relative/local/conditional
  phases count; global phase cancels. Custom objectives take
  `objective(target_matrix, projected_operator)`.
- `remove_vacuum=true` in `evolution_settings` retains a constant reference-vacuum
  energy subtraction without changing default infidelity. `energy_shift=:auto`
  restores integration-centering phase relative to that origin.
- Energy-origin choices are physical evolution options, not optimizer/native ODE
  keywords. See [conventions](../explanations/conventions.md).
- Fixed matrices/coefficients compile once; each objective updates runtime pulse
  values, stops and duration while retaining the input/output basis. Accepted
  results materialize concrete recipes for ordinary reevaluation.
- `evolution_settings.params` is reserved and rejected. Callbacks must not assume
  a public `integrator.p` layout; ordinary `evolve` still forwards solver params.

## Continue a fit

This continuation starts from the result's owned fitted coordinates:

```julia
next_problem = CalibrationProblem(result;
    evolution_settings=(; abstol=1e-8, reltol=1e-8))
next_result = solve(next_problem; maxiters=100)
```

- Reuse the captured model, mapping, target/state order, bounds and solve settings.
  Evolution overrides merge, including options such as `remove_vacuum`.
- Explicit `function_kwargs` replace all derivative hooks. Changing `adtype`
  with inherited hooks also requires explicit `function_kwargs`.
- Validation settings do not become continuation defaults. Valid unsuccessful
  candidates can seed another solve.
- Explicit `CalibrationProblem(result, paths, target; ...)` resets coordinates,
  even for identical-looking paths. Supply `lb`, `ub`, `function_kwargs`
  explicitly; use `nothing`, `nothing`, `(;)` to reset them.
- Integrality/constraint bounds reset on coordinate changes unless supplied again.
  Adapt callbacks to the new parameter/target order; mappings are never guessed.

## Replace the reference model

Use `model=replacement` to keep pulse definitions while changing the reference
basis or operating point. Supply explicit ordered `states` when starting from a
prepared gate. The replacement must already cache every complete operator product
needed by the added terms. Rebuild it with those terms if a product is missing.

Using the setup above, build a gate-only baseline of 0.3 GHz and a 0.1-GHz
relative drive, then reuse the original static model. This constructs a problem
without solving it.

```@example calibration_setup
rebased_trial = setpath(trial, "drive/amplitude", 0.1)
biased = build(device, rebased_trial; parameters=Dict(A => 0.3))
replacement_problem = CalibrationProblem(biased, ["drive/amplitude"], target;
    model=prepared.model, states=[(0,), (1,)])
@assert replacement_problem.prepared.parameters[A] == 0.3
replacement_hamiltonian = make_hamiltonian(replacement_problem.prepared)
@assert isapprox(replacement_hamiltonian(nothing, 0.5).data[1, 2], 0.4)
```

The added term contributes `0.4 X` in the retained coordinates. A coefficient
present in the replacement model instead takes that model's value. Inputs absent
from both the replacement and the added terms are discarded. A control still
requiring one fails route validation. Term defaults and the original prepared
capture remain unchanged.

`CalibrationProblem(result; model=replacement)` also retains fitted coordinates,
bounds, mappings and duration policy. Captured occupation labels can transfer.
Unlabeled coordinate kets require explicit states for the replacement basis.
Model replacement alone does not validate the candidate.

### Recover an affected historical calibration

Older replacement-model captures may have lost a gate-only override. A saved
zero baseline cannot reveal whether the original value was 0 or 0.3 GHz. Keep the
old result and files, reconstruct the preparation from the original physical
inputs and build-time overrides, then explicitly revalidate the reconstructed
result with `validate_calibration`. Without those inputs, the missing baseline
cannot be recovered from the artifact alone. Loading does not rewrite historical
results or repair their provenance.

## Symbolic pulse parameterization

Keep nominal pulses concrete; declare independent optimizer variables and their
linked physical outputs on `CalibrationProblem`.

Advanced two-control illustration: `prepared` has `q1_flux` and `coupler_flux`
controls; `targetCZ`/`computational` define the same ordered target space.
The excursion, idle, duration and gap names below are numerical setup inputs
from that physical experiment, not variables created by this snippet:

```julia
Symbolics.@variables Aq Ac T
problem = CalibrationProblem(prepared, targetCZ;
    variables=[Aq => q1_excursion, Ac => coupler_excursion, T => q1_duration],
    links=Dict("q1_flux/amplitude" => Aq,
               "coupler_flux/amplitude" => Ac,
               "q1_flux/duration" => T,
               "coupler_flux/duration" => T-duration_gap),
    states=computational,
    lb=[0.11-q1_idle, 0.15-coupler_idle, 40.0],
    ub=[0.135-q1_idle, 0.25-coupler_idle, 120.0],
    evolution_settings=(; abstol=1e-6, reltol=1e-6, remove_vacuum=true))
result = solve(problem; maxiters=100)
refinement = CalibrationProblem(result;
    evolution_settings=(; abstol=1e-8, reltol=1e-8))
refined = solve(refinement; maxiters=200)
collect(zip(refined.coordinates, refined.fitted_values))
fitted_duration = getpath(refined.recipe, "q1_flux/duration")
```

The optimizer has three coordinates and four physical outputs.

- `variables`: ordered vector/tuple of atomic `variable => initial` pairs.
  Dictionaries fail because bounds, derivatives, integrality and `solution.u`
  depend on that exact order. Symbolics equality defines identity.
- `links`: expressions using declared optimizer variables and trusted scalar
  operations, not physical defaults, runtime time or other field paths.
  Registered functions require their definitions/dependencies.
- Initial values materialize an independent starting candidate and may differ
  from nominal pulses. Pulse offsets are numeric optimization coordinates; a
  relative control keeps its captured reference baseline separate from that offset.
- `coordinates`: optimizer order. `paths`: canonical outputs sorted in symbolic
  mode, not optimizer order/dimension. The immutable `parameterization` owns links.
- Direct path mode keeps `coordinates == paths` in caller order. Discovery uses
  `calibration_parameters(gate)`, not `parameters/T`. Mixed/half declarations fail
  before native problem construction.

Geometry and capture:

- Bounds apply to coordinates. With a 10.5-ns gap, delays 0/5 ns and 5-ns ramps,
  `T∈[40,120]` gives the coupler duration `T-10.5` and at least 19.5-ns plateau.
- Linked fields update atomically, including sequences, nodes, carriers and
  custom envelope parameters. Constructors reject invalid geometry; finite
  differences can still cross physical limits. No hidden penalties/clipping occur.
- Handwritten derivatives/constraints need the complete chain rule.
- Owned `fitted_values` seed continuation independently of mutable native
  `solution.u`; `settings.problem.initial_values` records each run's start.
  Noninvertible links require no inverse solve; later native edits change no replay.
- Explicit new paths or variables/links reset coordinates using the rules above;
  symbolic replacements require both declarations. Model replacement retains
  mappings/fitted values with existing state-key/basis safeguards.
- Analytic links compile once; candidates resolve fields and timing before solving.
  Materialize pulse objects only for requested recipes and accepted provenance.
- Slepian bandwidth, legacy fields and explicit custom callback state use isolated
  per-candidate rebuilding outside callbacks. Inspect
  `parameterization.runtime_mode`: `:scalar_parameters` or `:rebuild_candidate`.
  Calibration support does not imply public scalar runtime binding for these fields.

## Capture and persistence

Portable device bundles use [schema 7](persistence.md) for native symbolic expressions.
Migration preserves recorded values. Missing physical inputs require the original
experiment records. Native checkpoints still require an exact environment
fingerprint. Use the original environment for native replay or the supported
portable workflow for transfer. See [saving and loading](persistence.md) for these distinct formats.

- `settings`: evolution, derivative/function and native problem settings,
  including bounds, integrality and sense.
- `provenance.prepared`: one captured model/recipe/component context;
  `provenance.objective`: the supplied metric. The numerical model alone is not
  the full persistent physical definition.
- Recipes, states, targets and mutable settings copy independently; arrays remain
  ordinary owned data. Callable external state is not frozen.
- Native solutions may retain problems/closures/backend objects. JLD round trips
  need compatible definitions; portable folders preserve a summary, settings,
  mappings and physical captures, with optional trusted native checkpoints.
- Old QuantumGate/CalibrationRecord layouts and named storage APIs need manual
  migration/rebuilding; historical compensated losses are not physical fidelity.

Continue to [save calibrated work](persistence.md) or the full
[transmon/sideband](../tutorials/transmon_resonator_control.md) and
[coupler-exchange](../tutorials/tunable_coupler_control.md) tutorials.
