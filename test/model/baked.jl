@testset "captured projection references and baked evaluation" begin
    device = QuantumDevice(:baked)
    q = add_component!(device, make_flux_tunable_transmon(:q, .3, 12.; dimension=7, flux=.12))
    flux = q.variables["flux"]
    local_recipe = Recipe(device, [q]; states=Dict(q=>0:3), free=(flux,))
    reference_leaf = build(device, Leaf(component=:q))
    P = QuantumDevices.projector_from_states(reference_leaf.states[1:4])
    baked = bake(device, local_recipe)
    @test !isnothing(baked.branch.evaluator)
    @test baked.branch.evaluator() ≈ baked.branch.model.H
    shifted = build(baked; parameters=Dict(flux=>.31))
    leaf = build(device, Leaf(component=:q); parameters=Dict(flux=>.31))
    expected = P'*leaf.H*P
    @test shifted.H ≈ expected
    @test norm(shifted.H.data - Diagonal(diag(shifted.H.data))) > 1e-5
    @test all(norm(shifted.H*ket-energy*ket) < 1e-8 for (ket,energy) in zip(shifted.states,shifted.spectrum))
    @test build(baked).H ≈ build(device, local_recipe).H
    @test build(baked; parameters=Dict(flux=>.31)).H ≈ shifted.H
    shifted.H.data[1,1] += 1
    @test build(baked; parameters=Dict(flux=>.31)).H ≈ expected
    @test_throws ArgumentError build(baked; parameters=Dict(q.variables["EC"]=>.4))
    @test_throws ArgumentError build(baked; parameters=Dict(flux=>NaN))
    @test_throws ArgumentError build(baked; parameters=Dict(:absent=>0))

    anchored = Recipe(device, [q]; states=Dict(q=>0:3), free=(flux,), at=(flux=>.12,))
    @test build(device, anchored; parameters=Dict(flux=>.31)).H ≈ expected
    @test build(device, anchored; parameters=Dict(flux=>.31)).parameters[flux] == .31

    join = Recipe(device, [q]; inputs=(mode=local_recipe,))
    final = Recipe(join; states=0:1, free=(flux,))
    fixed = bake(device, final)
    reference = build(fixed)
    compiler = make_hamiltonian(reference, [flux]; auto_time_dependence=false)
    @test build(fixed; parameters=Dict(flux=>.31)).H ≈ compiler(Dict(flux=>.31), 0.)

    adaptive = Recipe(join; states=0:1)
    adaptive_model = build(bake(device, adaptive); parameters=Dict(flux=>.31))
    @test adaptive_model.spectrum ≈ real.(QT.eigenenergies(expected))[1:2]
    @test all(norm(adaptive_model.H*ket-energy*ket) < 1e-8
        for (ket,energy) in zip(adaptive_model.states,adaptive_model.spectrum))

    untracked = Recipe(device, [q]; states=Dict(q=>0:3), free=(flux,), dressing=false)
    untracked_model = build(bake(device, untracked); parameters=Dict(flux=>.31))
    @test !untracked_model.eigensystem.tracking.tracked
    @test untracked_model.H ≈ expected
    @test_throws ArgumentError bake(device, Recipe(device, [q]; states=Dict(q=>0:1),
        free=(Symbolics.variable(:unrelated_input),)))
end

@testset "adaptive baked joins carry selected child phases" begin
    device = QuantumDevice(:adaptive_label_history)
    a = add_component!(device, make_qubit(:a; frequency=4.))
    b = add_component!(device, make_qubit(:b; frequency=5.))
    c = add_component!(device, make_qubit(:c; frequency=7.))
    frequency = a.variables["ν"]
    left = Recipe(device, [a]; states=Dict(a=>0:1), free=(frequency,))
    right = Recipe(device, [b]; states=Dict(b=>0:1))
    pair = Recipe(device, [a,b]; inputs=(left=left,right=right),
        interactions=[Interaction(:ab, .2a.operators["x"]*b.operators["x"])],
        dressing_options=(nsteps=2, overlap_threshold=.99))
    reduced = Recipe(pair; states=[(0,0),(1,0),(0,1)])
    spectator = Recipe(device, [c]; states=Dict(c=>0:1))
    combined = Recipe((pair=reduced, spectator=spectator);
        interactions=[Interaction(:ac, .03a.operators["z"]*c.operators["x"])],
        dressing_options=(nsteps=2, overlap_threshold=.99))
    baked = bake(device, combined)
    parameters = Dict(frequency=>4.00001)
    child = build(bake(device, reduced); parameters)
    model = build(baked; parameters)
    @test size(model.H) == (6,6)
    @test Set(model.labeling.keys) == Set((key...,level) for key in child.labeling.keys for level in 0:1)
    for key in model.labeling.keys
        phases = model.labeling.accuracy.phases(key)
        diagnostic = model.labeling.diagnostics(key)
        child_phases = child.labeling.accuracy.phases(key[1:2])
        @test phases.baking == child_phases.baking
        @test !isnothing(phases.evaluation)
        @test diagnostic.minimum_overlap == min(phases.baking.minimum_overlap, phases.evaluation.minimum_overlap)
        @test diagnostic.cumulative_log_overlap ≈ phases.baking.cumulative_log_overlap + phases.evaluation.cumulative_log_overlap
        @test diagnostic.low_overlap == (phases.baking.low_overlap || phases.evaluation.low_overlap)
        @test diagnostic.degenerate == (phases.baking.degenerate || phases.evaluation.degenerate)
    end
    @test !hasproperty(baked.branch.model.labeling.accuracy, :phases)
    @test all(isnothing(build(baked).labeling.accuracy.phases(key).evaluation) for key in model.labeling.keys)
end

@testset "baked label warnings preserve their history" begin
    device = QuantumDevice(:baked_label_history)
    a = add_component!(device, make_qubit(:a; frequency=4.))
    b = add_component!(device, make_qubit(:b; frequency=5.))
    add_interaction!(device, Interaction(:link, .2a.operators["x"]*b.operators["x"]))
    frequency = a.variables["ν"]
    raw = @model_recipe (a, b) begin
        left = retain(a, 0:1; free=(a.ν,))
        right = retain(b, 0:1)
        coupled = combine(left, right; interactions=:auto,
            dressing_options=(nsteps=2, overlap_threshold=.99))
        return retain(coupled, 0:1, 0:1)
    end
    prepared = raw(a, b)
    baked = bake(device, prepared; dressed_threads=1, tracking_threads=1)
    reference = build(baked)
    parameters = Dict(frequency=>4.00001)
    shifted = build(baked; parameters, dressed_threads=1, tracking_threads=1)
    threaded = build(baked; parameters, dressed_threads=2, tracking_threads=2)
    fresh = build(device, prepared; parameters, dressed_threads=1, tracking_threads=1)
    @test count(d->d.ambiguous, reference.labeling.diagnostics) == 2
    @test count(d->d.ambiguous, shifted.labeling.diagnostics) == 2
    @test shifted.H ≈ fresh.H
    @test shifted.spectrum ≈ fresh.spectrum
    @test threaded.H ≈ shifted.H
    @test threaded.labeling.keys == shifted.labeling.keys
    @test shifted.labeling.keys == reference.labeling.keys
    @test !hasproperty(fresh.labeling.accuracy, :phases)
    for key in shifted.labeling.keys
        old = reference.labeling.diagnostics(key)
        actual = shifted.labeling.diagnostics(key)
        phases = shifted.labeling.accuracy.phases(key)
        @test phases.baking == old
        @test !isnothing(phases.evaluation)
        @test !phases.evaluation.ambiguous
        @test actual.minimum_overlap == min(old.minimum_overlap, phases.evaluation.minimum_overlap)
        @test actual.cumulative_log_overlap ≈ old.cumulative_log_overlap + phases.evaluation.cumulative_log_overlap
        @test actual.low_overlap == old.low_overlap
        @test actual.degenerate == old.degenerate
        @test shifted.labeling.accuracy.minimum_overlaps(key) == actual.minimum_overlap
        @test shifted.labeling.accuracy.ambiguous(key) == actual.ambiguous
        @test threaded.labeling.diagnostics(key).minimum_overlap ≈ actual.minimum_overlap
        @test threaded.labeling.accuracy.phases(key) == phases
        @test reference.labeling.accuracy.phases(key).baking == old
        @test isnothing(reference.labeling.accuracy.phases(key).evaluation)
        # Phase annotations and their defensive public copies never alter the cache.
        @test baked.branch.model.labeling.diagnostics(key) == old
    end
    @test !hasproperty(baked.branch.model.labeling.accuracy, :phases)
    again = build(baked)
    @test collect(again.labeling.diagnostics) == collect(reference.labeling.diagnostics)
    @test all(isnothing(again.labeling.accuracy.phases(key).evaluation) for key in again.labeling.keys)
    @test collect(build(baked; parameters).labeling.accuracy.phases) == collect(shifted.labeling.accuracy.phases)

    captured = QuantumDevices._gate_reference(shifted)
    @test collect(captured.tracking.accuracy.phases) == collect(shifted.labeling.accuracy.phases)
    @test getfield(captured.tracking, :_accuracy).phases !== getfield(shifted.labeling, :_accuracy).phases
    @test all(abs2(dot(shifted.states(key).data, threaded.states(key).data)) ≈ 1 for key in shifted.labeling.keys)
end

using SymbolicQuantumTheory: @procedure

@procedure baked_stage_substitution(mode) begin
    @step substitute target => replacement
end

@testset "baked symbolic chains solve the final formula" begin
    device = QuantumDevice(:baked_symbolic)
    variables, parameters = component_parameters(:q; frequency=1.2, amplitude=.2)
    frequency, amplitude = variables["frequency"], variables["amplitude"]
    generators = Dict{String,Function}("x"=>(n->QT.sigmax()), "z"=>(n->QT.sigmaz()))
    operators, _ = component_operators(:q, generators)
    component = add_component!(device, Component(:q; variables, parameters, operators,
        operator_generators=generators,
        hamiltonian=frequency*operators["z"]+im*amplitude*operators["x"], dimension=2))
    intermediate = Recipe(device, [component], baked_stage_substitution;
        bindings=(target=frequency, replacement=2frequency))
    for dressing in (false, true)
        final = Recipe(intermediate, baked_stage_substitution;
            bindings=(target=amplitude, replacement=-im*amplitude), dressing)
        fresh = build(device, final)
        captured = build(bake(device, final))
        @test captured.H ≈ fresh.H
        @test captured.spectrum ≈ fresh.spectrum
        @test captured.eigensystem.tracking.tracked == dressing
        @test captured.eigensystem.keys == fresh.eigensystem.keys
    end

    pair_device = QuantumDevice(:baked_symbolic_pair)
    left = add_component!(pair_device, make_qubit(:left; frequency=1.1))
    right = add_component!(pair_device, make_qubit(:right; frequency=1.8))
    coupling = Symbolics.variable(:baked_symbolic_coupling)
    interaction = Interaction(:link, im*coupling*op(:left,:x)*op(:right,:x);
        defaults=Dict(coupling=>.07))
    anchor = Recipe(pair_device, [left,right]; interactions=[interaction], dressing=false)
    for dressing in (false, true)
        final = Recipe(anchor, baked_stage_substitution;
            systems=(:left,), bindings=(target=coupling, replacement=-im*coupling), dressing)
        fresh = build(pair_device, final)
        captured = build(bake(pair_device, final))
        @test captured.H ≈ fresh.H
        @test captured.spectrum ≈ fresh.spectrum
        @test captured.eigensystem.tracking.tracked == dressing
        @test captured.eigensystem.keys == fresh.eigensystem.keys
    end
end

@testset "baked evaluations reuse generator assignments" begin
    device = QuantumDevice(:baked_calls)
    parameter = Symbolics.variable(:baked_shared)
    calls = Ref(0)
    function counted_component(name)
        generators = Dict(
            OperatorRef(name,:x)=>(dim -> (calls[] += 1; QT.sigmax())),
            OperatorRef(name,:z)=>(dim -> (calls[] += 1; QT.sigmaz())))
        Component(name, (bias=parameter,), Dict(parameter=>.2), generators,
            parameter*op(name,:x)+op(name,:z), "custom", nothing, (;); dimension=2)
    end
    left = add_component!(device, counted_component(:left))
    right = add_component!(device, counted_component(:right))
    left_recipe = Recipe(device, [left]; states=Dict(left=>0:1), free=(parameter,))
    right_recipe = Recipe(device, [right]; states=Dict(right=>0:1), free=(parameter,))
    combined = Recipe(device, [left,right]; inputs=(left=left_recipe,right=right_recipe))
    baked = bake(device, combined)
    reference_calls = calls[]
    first = build(baked; parameters=Dict(parameter=>.4))
    build(baked; parameters=Dict(parameter=>.6))
    @test build(baked; parameters=Dict(parameter=>.4)).H ≈ first.H
    @test calls[] == reference_calls
    @test first.parameters[parameter] == .4
    @test all(last(input).parameters[parameter] == .4 for input in first.recipe.inputs)
end

@testset "prepared and baked execution thread controls" begin
    device = QuantumDevice(:prepared_baked_threads)
    q = add_component!(device,make_qubit(:q;frequency=4.))
    r = add_component!(device,make_qubit(:r;frequency=5.))
    interaction = Interaction(:threaded_link,.07op(:q,:x)*op(:r,:x))
    options = (thread_count=2,nsteps=3)
    factory = @model_recipe (q,r) begin
        @free q.ν
        left,right = retain((q,r),0:1,0:1;dressing_options=options)
        return combine(left,right;interactions=[interaction],dressing_options=options)
    end
    prepared = factory(q,r)
    parameters = Dict(q.variables["ν"]=>4.2)
    serial = bake(device,prepared;dressed_threads=1,tracking_threads=1)
    threaded = bake(device,prepared;dressed_threads=2,tracking_threads=2)
    @test threaded.branch.model.H ≈ serial.branch.model.H
    @test threaded.branch.model.spectrum ≈ serial.branch.model.spectrum
    @test threaded.branch.node.definition.dressing_options == serial.branch.node.definition.dressing_options
    @test serial.branch.node.definition.dressing_options.thread_count == 2

    reference = build(serial;parameters,dressed_threads=1,tracking_threads=1)
    candidates = (
        build(threaded;parameters,dressed_threads=2,tracking_threads=2),
        build(device,prepared;parameters,dressed_threads=1,tracking_threads=1),
        build(device,prepared;parameters,dressed_threads=2,tracking_threads=2),
        build(device,prepared,parameters;dressed_threads=2,tracking_threads=1),
        build(device,prepared;parameters,dressed_threads=2),
    )
    for model in candidates
        @test model.H ≈ reference.H
        @test model.spectrum ≈ reference.spectrum
        @test model.eigensystem.keys == reference.eigensystem.keys
        for key in reference.eigensystem.keys
            actual,expected = model.states(key),reference.states(key)
            @test actual*actual' ≈ expected*expected'
        end
        @test model.recipe.definition.dressing_options.thread_count == 2
    end

    # Public wrappers must forward controls to the existing validation boundary.
    for execute in (
        (;kwargs...) -> bake(device,prepared;kwargs...),
        (;kwargs...) -> build(device,prepared;kwargs...),
        (;kwargs...) -> build(device,prepared,Dict();kwargs...),
        (;kwargs...) -> build(serial;kwargs...),
    )
        @test_throws ArgumentError execute(;dressed_threads=0)
        @test_throws ArgumentError execute(;tracking_threads=0)
        @test_throws ArgumentError execute(;tracking_threads=nothing)
    end
end
