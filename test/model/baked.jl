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
