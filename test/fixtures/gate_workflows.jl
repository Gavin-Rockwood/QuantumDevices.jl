# These helpers also support save/load checks in independent Julia processes.
function portable_gate_workflow_fixture()
    device = QuantumDevice(:gate_workflows)
    q = add_component!(device, make_qubit(:q; frequency = .1))
    frequency = q.variables["ν"]
    a, b = Symbolics.variable(:portable_drive_a), Symbolics.variable(:portable_drive_b)
    base = Recipe(device, [q]; name = :merged_model)
    base.inputs.q.recipe.overrides[frequency] = .15
    left = draft(base)
    pulse = PulseSequence(Pulse(Constant(; duration = .1); amplitude = .1),
        Pulse(Constant(; duration = .2); amplitude = .2); delay = .4)
    first = QuantumGate(:first, GateRecipe(left;
        terms = [Interaction(:x, a * left.inputs.q.operators.x; defaults = Dict(a => 0.))],
        controls = [Control(:x, a, pulse)]))
    second = QuantumGate(:second, GateRecipe(base;
        terms = [Interaction(:z, b * base.inputs.q.operators.z; defaults = Dict(b => 0.))],
        controls = [Control(:z, b, Pulse(Constant(; duration = .8); amplitude = .05))]))
    add_gate!(device, :merged, first + second)

    replacement_recipe = Recipe(device, [q]; name = :replacement_model)
    term = Interaction(:drive, a * replacement_recipe.inputs.q.operators.x; defaults = Dict(a => 0.))
    gate = GateRecipe(replacement_recipe; terms = [term], controls = [Control(:drive, a,
        Pulse(Constant(; duration = 1.); amplitude = .1); relative = true)])
    prepared = build(device, gate; parameters = Dict(a => .3))
    shifted = build(device, replacement_recipe; parameters = Dict(frequency => .6))
    problem = CalibrationProblem(prepared, ["drive/amplitude"], Matrix{ComplexF64}(I, 2, 2);
        model = shifted, states = [(1,), (0,)], lb = [0.], ub = [.5])
    native = (; u = [.2], retcode = QuantumDevices.SciMLBase.ReturnCode.MaxIters, objective = .125)
    result = CalibrationResult(problem, native)
    historical = QuantumGate(:historical, result; allow_unsuccessful = true)
    historical.recipe = setpath(historical.recipe, "drive/amplitude", .25)
    add_gate!(device, :historical, historical)
    native.u[1] = .4 # The fitted coordinate is authoritative, not the mutable summary.
    return device
end

function check_portable_gate_workflow(device)
    QD = QuantumDevices
    frequency = device.components[:q].variables["ν"]
    a, b = Symbolics.variable(:portable_drive_a), Symbolics.variable(:portable_drive_b)
    merged = get_gate(device, :merged)
    model_recipe = device.recipes[merged.model_recipe]
    @test isempty(model_recipe.overrides)
    @test model_recipe.inputs.q.recipe.overrides[frequency] == .15
    @test !haskey(model_recipe.inputs.q.recipe.overrides, a)
    @test !haskey(model_recipe.inputs.q.recipe.overrides, b)
    built = build(device, merged)
    @test built.parameters[frequency] == .15
    @test built.parameters[a] == built.parameters[b] == 0.
    @test merged.duration_policy === :explicit
    @test merged.duration == .8
    sequence = merged.controls[1].pulse
    join, stop = .4 + .1, .4 + (.1 + .2)
    @test sequence(prevfloat(join)) == .1
    @test sequence(join) == .2
    @test sequence(stop) == .2
    @test sequence(nextfloat(stop)) == 0.
    H = make_hamiltonian(built)
    # Retained states are energy ordered: the positive-frequency ground state has z=-1.
    x, z = ComplexF64[0 1; 1 0], ComplexF64[-1 0; 0 1]
    for (time, drive) in ((.2, 0.), (prevfloat(join), .1), (join, .2), (stop, .2))
        @test Matrix(H(nothing, time).data) ≈ (.15 / 2 + .05) * z + drive * x
    end

    historical = get_gate(device, :historical)
    result = historical.calibration
    @test getpath(historical.recipe, "drive/amplitude") == .25
    @test getpath(result.recipe, "drive/amplitude") == .2
    @test Matrix(make_hamiltonian(build(device, historical))(nothing, .5).data) ≈ .3 * z + .55 * x
    @test result.fitted_values == (.2,)
    @test result.solution.u == [.4]
    @test result.solution.retcode == QD.SciMLBase.ReturnCode.MaxIters
    @test result.solution.objective == .125
    @test result.state_keys == ((1,), (0,))
    @test result.validation === nothing
    @test result.provenance.prepared.parameters[a] == .3
    @test result.provenance.prepared.parameters[frequency] == .6
    @test result.provenance.prepared.recipe.model_recipe.overrides[a] == .3
    @test (source = :calibration, path = (:historical,), node = ()) in device.parameters[string(a)][.3]
    @test (source = :recipe, path = (:merged_model,), node = (:q,)) in device.parameters[string(frequency)][.15]
    for continuation in (CalibrationProblem(result), CalibrationProblem(result; model = result.provenance.prepared.model))
        @test continuation.initial_values == (.2,)
        @test continuation.state_spec.state_keys == ((1,), (0,))
        @test continuation.prepared.parameters[a] == .3
        @test continuation.prepared.parameters[frequency] == .6
        @test continuation.prepared.recipe.duration_policy === :auto
        @test Matrix(make_hamiltonian(continuation.prepared)(nothing, .5).data) ≈ .3 * z + .5 * x
    end
    return nothing
end

