@testset "merging working gates" begin
    device = QuantumDevice(:merged_gates)
    q1 = add_component!(device,make_qubit(:q1;frequency=.13))
    q2 = add_component!(device,make_qubit(:q2;frequency=.21))
    coupling = Interaction(:coupling,.017op(:q1,:x)*op(:q2,:x))
    recipe = Recipe(device,[q1,q2];interactions=[coupling])
    idle_model = build(device,recipe)
    a,b = Symbolics.variable(:merge_a),Symbolics.variable(:merge_b)
    function driven(name,target,owner,pulse;duration=nothing)
        local_recipe = draft(recipe)
        local_recipe.overrides[target] = 0.
        term = Interaction(:charge_drive,target*getproperty(local_recipe.inputs,owner).operators.x)
        return QuantumGate(name,GateRecipe(local_recipe;terms=[term],controls=[Control(:drive,target,pulse)],duration))
    end
    pa = Pulse(Constant(;duration=.2),.47;amplitude=.07,phase=.2)
    pb = Pulse(Constant(;duration=.3),.61;amplitude=-.04,phase=-.3)
    ga,gb = driven(:first,a,:q1,pa),driven(:second,b,:q2,pb)
    merged = ga + gb
    @test merged isa QuantumGate
    @test merged.calibration === nothing
    @test merged.duration == .3
    @test length(merged.controls) == length(merged.terms) == 2
    @test allunique(c.name for c in merged.controls)
    @test allunique(t.name for t in merged.terms)
    @test merged.controls[1].pulse.recipe(.13) == pa.recipe(.13)
    @test merged.controls[2].pulse.recipe(.23) == pb.recipe(.23)
    @test ga.duration == .2 && length(ga.controls) == length(ga.terms) == 1
    @test ga.controls[1].name === gb.controls[1].name === :drive

    manual_recipe = draft(recipe)
    manual_recipe.overrides[a] = 0.
    manual_recipe.overrides[b] = 0.
    manual = GateRecipe(manual_recipe;terms=[Interaction(:a,a*manual_recipe.inputs.q1.operators.x),Interaction(:b,b*manual_recipe.inputs.q2.operators.x)],
        controls=[Control(:a,a,pa),Control(:b,b,pb)])
    # The cached idle model path must work without building another model.
    H = make_hamiltonian(idle_model,ga+gb)
    expected = make_hamiltonian(idle_model,manual)
    for t in (0.,.07,.19,.25,.35)
        @test H(nothing,t) ≈ expected(nothing,t)
    end
    @test H(nothing,.35) ≈ make_hamiltonian(idle_model)
    @test unitary(evolve(build(device,merged);abstol=1e-11,reltol=1e-11)).data ≈
        unitary(evolve(build(device,manual);abstol=1e-11,reltol=1e-11)).data atol=2e-8

    coalesced = ga + ga
    @test length(coalesced.controls) == length(coalesced.terms) == 1
    @test make_hamiltonian(idle_model,coalesced)(nothing,.1) ≈ make_hamiltonian(idle_model,ga)(nothing,.1)
    longer = QuantumGate(:longer,GateRecipe(ga.recipe.model_recipe;controls=ga.controls,terms=ga.terms,duration=.4))
    @test (ga+longer).duration == .4
    @test (longer+ga).duration == .4
    @test length((ga+gb+ga).controls) == 2
    changed = driven(:conflicting,a,:q1,setpath(pa,"carrier/phase",.8))
    error = try ga+changed; nothing catch e; e end
    @test error isa ArgumentError
    @test occursin("first",sprint(showerror,error)) && occursin("conflicting",sprint(showerror,error))
    ga.recipe = setpath(ga.recipe,"drive/amplitude",.9)
    @test merged.controls[1].pulse.recipe(.13) == pa.recipe(.13)

    bad = draft(recipe)
    bad.overrides[q1.variables["ν"]] = .9
    @test_throws ArgumentError gb+QuantumGate(:bad,GateRecipe(bad;duration=.1))
    reduced = Recipe(device,[q1,q2];states=Dict(q1=>[0]),interactions=[coupling])
    @test_throws ArgumentError gb+QuantumGate(:reduced,GateRecipe(reduced;duration=.1))
    named1 = QuantumGate(:named1,GateRecipe(:shared;duration=.1))
    named2 = QuantumGate(:named2,GateRecipe(:shared;duration=.2))
    @test (named1+named2).model_recipe === :shared
    @test_throws ArgumentError named1+gb
end
