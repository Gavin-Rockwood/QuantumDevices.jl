struct RegistrationPayload{T}
    value::Int
end

@testset "semantic recipe fingerprints" begin
    QD = QuantumDevices
    d = QuantumDevice(:fingerprints)
    q = add_component!(d,make_qubit(:q;frequency=5.))
    r = Recipe(d,[q];states=Dict(q=>[0,1]))
    saved = QD.snapshot_recipe(d,r)
    fresh = Recipe(d,[q];states=Dict(q=>[0,1]))
    @test r.hash == saved.hash == fresh.hash
    @test QD.recipe_equivalent(r,saved)
    @test QD.recipe_equivalent(saved,draft(saved))
    @test :hash in propertynames(r)
    @test_throws Exception setproperty!(r,:hash,UInt(0))
    edited = draft(saved)
    previous = edited.hash
    edited.overrides[q.variables["ν"]] = 5.2
    @test edited.hash != previous
    @test !QD.recipe_equivalent(edited,saved)
    @test !QD.recipe_equivalent(r,Recipe(d,[q];states=Dict(q=>[1,0])))
    @test !QD.recipe_equivalent(Leaf(component=:q,dimension=2),Leaf(component=:q,dimension=3))
    a,b = Symbolics.variable(:fingerprint_a),Symbolics.variable(:fingerprint_b)
    @test Leaf(component=:q,parameters=Dict(a=>1.,b=>2.)).hash ==
        Leaf(component=:q,parameters=Dict(b=>2.,a=>1.)).hash
    @test !QD.recipe_equivalent(Leaf(component=:q,parameters=Dict(a=>1)),
        Leaf(component=:q,parameters=Dict(a=>1.)))
    function payload_recipe(payload)
        Recipe(d,[q];interactions=[Interaction(:shift,a*q.operators["z"];metadata=(;payload))])
    end
    @test !QD.recipe_equivalent(payload_recipe(RegistrationPayload{Int}(1)),
        payload_recipe(RegistrationPayload{Float64}(1)))
    @test !QD.recipe_equivalent(payload_recipe(Int[]),payload_recipe(Float64[]))
    @test !QD.recipe_equivalent(payload_recipe(reshape(Int[],0,2)),
        payload_recipe(reshape(Float64[],0,2)))
    @test !isequal(QD._recipe_key(RegistrationPayload{Int}(1),Dict{Symbol,Int}()),
        QD._recipe_key((RegistrationPayload{Int},(1,)),Dict{Symbol,Int}()))
    populated = payload_recipe([1.,2.])
    @test QD.recipe_equivalent(populated,QD.snapshot_recipe(d,populated))
    @test populated.hash == draft(populated).hash
    calls = Ref(0)
    generator = n -> (calls[] += 1; error("comparison must not generate operators"))
    left = Leaf(component=:q,generators=Dict(OperatorRef(:q,:x)=>generator))
    @test QD.recipe_equivalent(left,draft(left))
    @test left.hash == draft(left).hash
    @test calls[] == 0
    foreign = draft(r)
    original = foreign.inputs.q
    foreign_inputs = (q=QD.InputBinding(original.name,original.recipe,original.owners,
        gensym(:foreign),original.operator_names),)
    invalid = QD.CompositeRecipe(foreign.components,foreign_inputs,foreign.states,foreign.overrides,
        foreign.interactions,foreign.max_dimension,foreign.scope,foreign.dressing,
        foreign.dressing_options,foreign.control_maps)
    @test !QD.recipe_equivalent(r,invalid)
    map1 = test_linear_map(:bias;input=:v,output=q.variables["ν"],gain=1.)
    map2 = test_linear_map(:bias;input=:v,output=q.variables["ν"],gain=2.)
    @test !QD.recipe_equivalent(Leaf(component=:q,control_maps=Dict(:bias=>map1)),
        Leaf(component=:q,control_maps=Dict(:bias=>map2)))
end

@testset "gate model registration and preservation" begin
    QD = QuantumDevices
    d = QuantumDevice(:registration)
    q = add_component!(d,make_qubit(:q;frequency=5.))
    base = Recipe(d,[q];name=:shared_idle)
    A = Symbolics.variable(:registered_drive)
    function driven(name,value;model=base)
        recipe = draft(model)
        recipe.overrides[A] = value
        term = Interaction(:drive,A*recipe.inputs.q.operators.x)
        return QuantumGate(name,GateRecipe(recipe;terms=[term],duration=.1))
    end
    first = driven(:first,.1)
    original = first.recipe
    before = build(d,first)
    @test add_gate!(d,first) === first
    @test first.model_recipe === :shared_idle
    @test length(d.recipes) == 1
    @test !haskey(d.recipes[:shared_idle].overrides,A)
    @test first.terms[1].defaults[A] == .1
    @test first.controls === original.controls
    @test make_hamiltonian(build(d,first)) ≈ make_hamiltonian(before)
    @test make_hamiltonian(before.model,first;device=d) ≈ make_hamiltonian(before)
    @test check_endpoints(before.model,first;device=d)
    @test_throws ArgumentError make_hamiltonian(before.model,first)
    second = driven(:second,.2)
    add_gate!(d,second)
    @test second.model_recipe === first.model_recipe
    @test second.terms[1].defaults[A] == .2
    @test length(d.recipes) == 1
    add_gate!(d,:alias,first)
    @test get_gate(d,:alias) === first
    @test original.model_recipe isa Recipe
    duplicate = driven(:duplicate,.3;model=Recipe(d,[q];parameters=Dict(q.variables["ν"]=>6.),name=:different_idle))
    duplicate_recipe = duplicate.recipe
    @test_throws ArgumentError add_gate!(d,:first,duplicate)
    @test duplicate.recipe === duplicate_recipe
    @test length(d.recipes) == 1
    bad = QuantumGate(:bad,GateRecipe(:absent;duration=.1))
    @test_throws ArgumentError add_gate!(d,bad)
    @test bad.model_recipe === :absent
    @test !haskey(d.gates,:bad)
    @test length(d.recipes) == 1
    replace_gate!(d,:second,duplicate)
    @test duplicate.model_recipe === :different_idle
    @test get_gate(d,:second) === duplicate
    missing_gate = QuantumGate(:missing,GateRecipe(base;
        terms=[Interaction(:drive,A*q.operators["x"])],duration=.1))
    add_gate!(d,missing_gate)
    @test ismissing(missing_gate.terms[1].defaults[A])
    @test_throws ArgumentError build(d,missing_gate)
    mktempdir() do root
        folder = joinpath(root,"device")
        save_device(folder,d)
        restored = load_device(folder)
        @test get_gate(restored,:first) === get_gate(restored,:alias)
        @test get_gate(restored,:first).model_recipe === :shared_idle
        @test get_gate(restored,:missing).model_recipe === :shared_idle
        @test length(restored.recipes) == 2
        @test make_hamiltonian(build(restored,get_gate(restored,:first))) ≈ make_hamiltonian(before)
    end
end

@testset "recipe lookup handles registry edits and hash collisions" begin
    QD = QuantumDevices
    d = QuantumDevice(:lookup)
    q = add_component!(d,make_qubit(:q;frequency=5.))
    base = Recipe(d,[q])
    add_recipe!(d,:z,base)
    add_recipe!(d,:a,base)
    @test QD.equivalent_recipe_name(d,base) === :a
    delete!(d.recipes,:a)
    @test QD.equivalent_recipe_name(d,base) === :z
    changed = Recipe(d,[q];parameters=Dict(q.variables["ν"]=>6.))
    replace_recipe!(d,:z,changed)
    @test isnothing(QD.equivalent_recipe_name(d,base))
    # Force a candidate hash collision while retaining a different complete key.
    index = getfield(d,:_recipe_index)
    entry = index.entries[:z]
    index.entries[:z] = (entry[1],true,base.hash,entry[4])
    @test isnothing(QD.equivalent_recipe_name(d,base))
    editable = draft(base)
    d.recipes[:z] = editable
    @test QD.equivalent_recipe_name(d,base) === :z
    editable.overrides[q.variables["ν"]] = 7.
    @test isnothing(QD.equivalent_recipe_name(d,base))
    @test !(:_recipe_index in propertynames(d))
end

@testset "detached definitions and current registry compatibility" begin
    QD = QuantumDevices
    d = QuantumDevice(:detach)
    q = add_component!(d,make_qubit(:q;frequency=5.))
    base = Recipe(d,[q])
    add_recipe!(d,:base,base)
    gate = QuantumGate(:idle,GateRecipe(base;duration=.1);metadata=(notes=["working"],))
    prepared = build(d,gate)
    add_gate!(d,gate)
    attach_artifact!(gate,:model,prepared.model)
    isolated = detach(d,gate)
    @test isolated !== gate
    @test isolated.model_recipe isa Recipe
    @test gate.model_recipe === :base
    @test length(d.recipes) == 1
    @test isolated.artifacts !== gate.artifacts
    @test isolated.artifacts[:model] !== gate.artifacts[:model]
    push!(isolated.metadata.notes,"detached")
    @test gate.metadata.notes == ["working"]
    @test make_hamiltonian(prepared.model,isolated) ≈ make_hamiltonian(prepared)
    @test detach(d,gate.recipe).model_recipe isa Recipe
    @test QD.recipe_equivalent(detach(d,:base),d.recipes[:base])
    mktempdir() do root
        restored = load(save(isolated;path=root))
        fresh_device = QuantumDevice(:fresh)
        add_component!(fresh_device,q)
        @test restored.model_recipe isa Recipe
        @test isempty(fresh_device.recipes)
        @test make_hamiltonian(build(fresh_device,restored)) ≈ make_hamiltonian(prepared)
    end
    replace_recipe!(d,:base,Recipe(d,[q];parameters=Dict(q.variables["ν"]=>6.)))
    @test_throws ArgumentError make_hamiltonian(prepared.model,gate;device=d)
    current = detach(d,gate)
    @test_throws ArgumentError make_hamiltonian(prepared.model,current)
    @test make_hamiltonian(prepared.model,isolated) ≈ make_hamiltonian(prepared)
    @test make_hamiltonian(prepared) ≈ make_hamiltonian(build(d,isolated))
    A = Symbolics.variable(:detached_missing)
    missing_gate = QuantumGate(:missing,GateRecipe(base;
        terms=[Interaction(:drive,A*q.operators["x"])],duration=.1))
    add_gate!(d,missing_gate)
    @test ismissing(detach(d,missing_gate).terms[1].defaults[A])

    controlled = build(d,GateRecipe(base;controls=[Control(:frequency,q.variables["ν"],
        Pulse(Constant(;duration=.1);duration=.1,amplitude=.01,offset=5.))]))
    problem = CalibrationProblem(controlled,["frequency/amplitude"],Matrix{ComplexF64}(I,2,2))
    result = CalibrationResult(problem,(;u=[.02],retcode=QD.SciMLBase.ReturnCode.MaxIters))
    calibrated = QuantumGate(:calibrated,controlled.recipe)
    calibrated.calibration = result
    historical = result.recipe
    add_gate!(d,calibrated)
    @test calibrated.calibration === result
    @test result.recipe === historical
    @test result.recipe.model_recipe isa Recipe
    detached = detach(d,calibrated)
    @test detached.calibration !== result
    @test detached.calibration.recipe.model_recipe isa Recipe
    @test detached.calibration.target !== result.target
end

@testset "recipe names, registration and standalone saving" begin
    QD = QuantumDevices
    d = QuantumDevice(:named_recipes)
    q = add_component!(d,make_qubit(:q;frequency=5.))
    first = Recipe(d,[q];name="idle")
    @test first.name === :idle
    @test draft(first).name === :idle
    @test detach(d,first).name === :idle
    @test build(d,first).recipe.name === :idle
    generated = Recipe(d,[q])
    @test generated.name isa Symbol
    @test generated.name != Recipe(d,[q]).name
    @test draft(generated).name === generated.name
    @test first.hash == generated.hash
    @test QD.recipe_equivalent(first,generated)
    saved = add_recipe!(d,first)
    @test saved.name === :idle
    @test add_recipe!(d,draft(first)) === saved
    @test first !== saved
    alias = Recipe(d,[q];name=:alias)
    @test add_recipe!(d,alias).name === :alias
    @test length(d.recipes) == 2
    changed = Recipe(d,[q];name=:idle,parameters=Dict(q.variables["ν"]=>6.))
    @test_throws ArgumentError add_recipe!(d,changed)
    @test d.recipes[:idle] === saved
    @test_throws ArgumentError add_recipe!(d,:idle,first)
    @test add_recipe!(d,:explicit,first).name === :explicit
    @test first.name === :idle
    @test replace_recipe!(d,:explicit,alias).name === :explicit
    @test_throws ArgumentError Recipe(d,[q];name="")
    @test Leaf(component=:q,name="leaf").name === :leaf
    @test Combine(inputs=[Input(:q,Leaf(component=:q),[0,1])],name="combined").name === :combined
    preferred = Recipe(d,[q];name=:new_basis,states=Dict(q=>[0]))
    gate = QuantumGate(:preferred,GateRecipe(preferred;duration=.1))
    add_gate!(d,gate)
    @test gate.model_recipe === :new_basis
    @test_throws ArgumentError add_gate!(d,QuantumGate(:conflict,GateRecipe(changed;duration=.1)))
    @test !haskey(d.gates,:conflict)
    @test length(d.recipes) == 4
    mktempdir() do root
        path = save(first;path=root)
        @test basename(path) == "idle"
        restored = load(path)
        @test restored isa Recipe
        @test restored.name === :idle
        @test QD.recipe_equivalent(restored,first)
        @test make_hamiltonian(build(d,restored)) ≈ make_hamiltonian(build(d,first))
        renamed_path = save(first;name="different_folder",path=root)
        @test basename(renamed_path) == "different_folder"
        @test load(renamed_path).name === :idle
    end
    # The reader accepts missing legacy names, without relaxing unknown fields.
    writer = QD.RecordWriter()
    reference = QD.intern_recipe!(writer,first,"legacy")
    for record in values(writer.recipes)
        delete!(record["fields"],"name")
    end
    reader = QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
    legacy = QD.restore_recipe_reference(reader,reference,"legacy")
    @test legacy.name isa Symbol
    @test QD.recipe_equivalent(legacy,first)
end

@testset "cached model rejects changed captured defaults" begin
    d = QuantumDevice(:changed_defaults)
    q = add_component!(d,make_qubit(:q;frequency=5.))
    base = Recipe(d,[q];name=:idle)
    gate = QuantumGate(:idle,GateRecipe(base;duration=.1))
    model = build(d,base)
    shifted_point = build(d,base;parameters=Dict(q.variables["ν"]=>5.3))
    add_gate!(d,gate)
    @test make_hamiltonian(shifted_point,gate;device=d) ≈ make_hamiltonian(shifted_point)
    q.parameters["ν"] = 6.
    replace_recipe!(d,:idle,Recipe(d,[q];name=:idle))
    @test_throws ArgumentError make_hamiltonian(model,gate;device=d)
    @test_throws ArgumentError check_endpoints(model,gate;device=d)
    @test_throws ArgumentError make_hamiltonian(model,detach(d,gate))
    nested = Recipe(d,:idle;name=:nested)
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(nested;duration=.1);device=d)
end

@testset "register and detach merged implicit defaults" begin
    d = QuantumDevice(:registered_merge)
    q = add_component!(d, make_qubit(:q; frequency=5.))
    base = Recipe(d, [q]; name=:shared_merge)
    a, b = Symbolics.variable(:registered_a), Symbolics.variable(:registered_b)
    function gate(name, variable, operator, value)
        local_model = draft(base)
        local_model.overrides[variable] = value
        term = Interaction(:drive, variable*getproperty(local_model.inputs.q.operators, operator))
        QuantumGate(name, GateRecipe(local_model; terms=[term], duration=.2))
    end
    merged = gate(:a, a, :x, .1)+gate(:b, b, :z, .2)
    add_gate!(d, merged)
    @test merged.model_recipe === :shared_merge
    @test !haskey(d.recipes[:shared_merge].overrides, a)
    @test !haskey(d.recipes[:shared_merge].overrides, b)
    @test !haskey(d.recipes[:shared_merge].parameters, a)
    @test !haskey(d.recipes[:shared_merge].parameters, b)
    isolated = detach(d, merged)
    @test isolated.model_recipe isa Recipe
    @test isempty(isolated.model_recipe.overrides)
    @test isolated.terms[1].defaults[a] == .1
    @test isolated.terms[2].defaults[b] == .2
    shifted = build(d, base; parameters=Dict(q.variables["ν"]=>4.8))
    @test make_hamiltonian(shifted, isolated) ≈ make_hamiltonian(shifted, merged; device=d)
    @test isolated.terms !== merged.terms
end
