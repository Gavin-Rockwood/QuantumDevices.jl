@testset "registered recipe snapshots and editable drafts" begin
    device = QuantumDevice(:snapshots)
    q = add_component!(device, make_qubit(:q; frequency=5.0))
    child = Recipe(device, [q]; states=Dict(q=>[0,1]), parameters=Dict(q.variables["ν"]=>5.2))
    coupling = Symbolics.variable(:snapshot_shift)
    original_parameters=Dict(coupling=>.1)
    interaction = Interaction(:shift, (coupling)*child.inputs.q.operators.z)
    merge!(child.overrides, original_parameters)
    add_interaction!(child, interaction)
    saved_child = add_recipe!(device, :child, child)
    target = Recipe(device, [q]; inputs=(child=:child,), states=Dict(:child=>[1,0]))
    saved_target = add_recipe!(device, :target, target)
    reference = build(device, :target)
    child.overrides[q.variables["ν"]] = 9.0
    child.states[:q][1] = 1
    empty!(child.interactions)
    empty!(original_parameters)
    child.overrides[coupling] = .9
    @test_throws Exception (child.dressing_options.nsteps = 9)
    @test saved_child.overrides[q.variables["ν"]] == 5.2
    @test collect(saved_child.states[:q]) == [0,1]
    @test length(saved_child.interactions) == 1
    @test saved_child.overrides[coupling] == .1
    @test saved_child.dressing_options.nsteps == 20
    @test build(device,:target).spectrum ≈ reference.spectrum
    @test saved_target !== target
    @test saved_target.inputs.child.recipe === saved_child ||
        get_hamiltonian(device,saved_target.inputs.child.recipe) == get_hamiltonian(device,saved_child)
    @test_throws Exception (saved_child.overrides[q.variables["ν"]] = 8.0)
    @test_throws Exception (saved_child.states[:q][1] = 1)
    @test_throws Exception push!(saved_child.interactions,interaction)
    @test_throws Exception (saved_child.overrides[coupling] = .2)
    @test_throws Exception (saved_child.dressing_options.nsteps = 8)
    trial = draft(saved_target)
    trial.overrides[q.variables["ν"]] = 6.0
    @test trial.overrides isa Dict
    @test trial.inputs.child.recipe.overrides isa Dict
    unchanged = draft(saved_target)
    @test build(device,unchanged).spectrum ≈ reference.spectrum
    @test repr(MIME"text/plain"(),graph(device,unchanged)) == repr(MIME"text/plain"(),graph(device,saved_target))
    local_trial = draft(saved_child)
    @test local_trial.scope != saved_child.scope
    @test only(QuantumDevices.refs(local_trial.interactions[1].expression,:op)).scope == local_trial.scope
    add_interaction!(local_trial,Interaction(:new_shift,.2*local_trial.inputs.q.operators.z))
    @test length(local_trial.interactions)==2 && length(saved_child.interactions)==1
    replacement = replace_recipe!(device,:child,Recipe(device,[q];parameters=Dict(q.variables["ν"]=>7.)))
    @test replacement === device.recipes[:child]
    @test build(device,:target).spectrum ≈ reference.spectrum
    @test reference.recipe.definition.inputs.child.recipe.overrides[q.variables["ν"]] == 5.2
    model = build(device,trial)
    old_spectrum = copy(model.spectrum)
    trial.overrides[q.variables["ν"]] = 8.0
    trial.states[:child][1] = 0
    @test model.parameters[q.variables["ν"]]==6.
    @test model.recipe.definition.overrides[q.variables["ν"]]==6.
    @test model.spectrum==old_spectrum
    @test_throws Exception (model.parameters[q.variables["ν"]]=99.)
    @test_throws Exception push!(model.recipe.inputs,:oops=>model.recipe)
    @test_throws ArgumentError add_recipe!(device,:target,Recipe(device,[q]))
    bad = Combine(inputs=[Input(:missing,:missing,[0])])
    @test_throws ArgumentError add_recipe!(device,:failed,bad)
    @test !haskey(device.recipes,:failed)
    @test_throws ArgumentError replace_recipe!(device,:target,bad)
    @test device.recipes[:target] === saved_target
    @test_throws ArgumentError replace_recipe!(device,:absent,unchanged)
end

@testset "leaf options and legacy interaction capture" begin
    d=QuantumDevice(:legacy_snapshots)
    q=add_component!(d,make_qubit(:q))
    generators=Dict(OperatorRef(:q,:x)=>q.operator_generators["x"])
    leaf=Leaf(component=:q,generators=generators)
    saved=add_recipe!(d,:leaf,leaf)
    empty!(generators)
    @test length(saved.generators)==1
    @test_throws Exception empty!(saved.generators)
    trial=draft(saved)
    empty!(trial.generators)
    @test length(saved.generators)==1
    add_interaction!(d,Interaction(:physical,.1*op(:q,:z)))
    combine=Combine(inputs=[Input(:q,:leaf,[0,1])],interactions=[:physical])
    frozen=add_recipe!(d,:combine,combine)
    before=build(d,:combine).spectrum
    d.interactions[:physical]=Interaction(:physical,.9*op(:q,:z))
    @test build(d,:combine).spectrum≈before
    @test build(d,draft(frozen)).spectrum≈before
    combine.inputs[1].states[1]=1
    @test collect(frozen.inputs[1].states)==[0,1]
end

@testset "generator configuration belongs to ordinary closures" begin
    d = QuantumDevice(:closure_configuration)
    q = add_component!(d, make_qubit(:q))
    payload = [1.0, 2.0]
    generator = dimension -> payload[1] * QT.sigmax()
    recipe = Leaf(component=:q, generators=Dict(OperatorRef(:q,:x)=>generator))
    saved = add_recipe!(d,:saved,recipe)
    @test saved.generators[OperatorRef(:q,:x)] === generator
    @test build(d,:saved).operators[OperatorRef(:q,:x)] ≈ QT.sigmax()
    # Snapshot ownership does not pretend to freeze externally captured state.
    payload[1] = 2.0
    @test build(d,:saved).operators[OperatorRef(:q,:x)] ≈ 2 * QT.sigmax()
end

@testset "snapshot collection storage is independent of collection length" begin
    QD = QuantumDevices
    @test typeof(QD.RecipeVector([1])) === typeof(QD.RecipeVector(collect(1:50)))
    @test typeof(QD.RecipeArray(ones(Int, 1, 2))) === typeof(QD.RecipeArray(ones(Int, 10, 20)))
    @test typeof(QD.RecipeMap(Dict(:a => 1))) === typeof(QD.RecipeMap(Dict(:a => 1, :b => 2)))
    @test typeof(QD.RecipeVector(Int[])) === typeof(QD.RecipeVector([1]))
    @test typeof(QD.RecipeMap(Dict{Symbol,Int}())) === typeof(QD.RecipeMap(Dict(:a => 1)))

    source = Dict(:values => [[1, 2]], :matrix => reshape(collect(1:4), 2, 2))
    saved = QD.RecipeMap(source)
    source[:values][1][1] = 99
    source[:matrix][1] = 99
    @test saved[:values][1][1] == 1
    @test saved[:matrix][1] == 1
    empty!(saved.items)
    empty!(saved[:values].items)
    saved[:matrix].items[1] = 88
    @test length(saved) == 2
    @test length(saved[:values]) == 1
    @test saved[:matrix][1] == 1
    @test_throws Exception (saved[:values][1][1] = 88)
    @test_throws Exception (saved[:matrix][1] = 88)
    @test QD.recipe_value_stable(saved)
    @test !QD.recipe_value_stable(source)
    @test QD.freeze_recipe_value(saved) == saved
    trial = QD.thaw_recipe_value(saved)
    trial[:values][1][1] = 77
    trial[:matrix][1] = 77
    @test saved[:values][1][1] == saved[:matrix][1] == 1
    @test size(trial[:matrix]) == (2, 2)
    copied = copy(saved[:values])
    empty!(copied)
    @test length(saved[:values]) == 1

    d = QuantumDevice(:runtime_aliases)
    q = add_component!(d, make_qubit(:q))
    r = add_component!(d, make_qubit(:r))
    one = Recipe(d, [q]; states = Dict(q => [0, 1]))
    renamed = Recipe(d, (other = one,); states = [0, 1])
    pair = Recipe(d, [q, r]; states = Dict(q => [0, 1], r => [0, 1]))
    named_items = Recipe(d, (items = one,))
    @test named_items.inputs.items === named_items.inputs[:items]
    @test typeof(one.inputs) === typeof(renamed.inputs) === typeof(pair.inputs)
    @test keys(one.inputs) == (:q,)
    @test keys(pair.inputs) == (:q, :r)
    @test propertynames(renamed.inputs) == (:other,)
    @test renamed.inputs.other === renamed.inputs[:other] === renamed.inputs[1]
    @test only(pairs(renamed.inputs)) == (:other => renamed.inputs.other)
    empty!(values(renamed.inputs))
    @test length(renamed.inputs) == 1
    @test_throws Exception (renamed.inputs.other = one.inputs.q)
    captured = QD.snapshot_recipe(d, renamed)
    @test typeof(QD.snapshot_recipe(d, one)) === typeof(QD.snapshot_recipe(d, pair)) === typeof(captured)
    @test QD.recipe_value_stable(captured)
    @test !QD.recipe_value_stable(renamed)
    @test QD.freeze_recipe_value(captured) === captured
    trial = draft(captured)
    trial.inputs.other.recipe.states[:q][1] = 1
    @test captured.inputs.other.recipe.states[:q][1] == 0
    @test QD.recipe_equivalent(captured, renamed)
    @test QD.recipe_hash(captured) == QD.recipe_hash(renamed)
end

@testset "projection reference metadata capture" begin
    device = QuantumDevice(:projection_metadata)
    q = add_component!(device, make_qubit(:q))
    frequency = q.variables["ν"]
    source = Recipe(device, [q])
    free = [frequency]
    at = [frequency => 5.2]
    recipe = Recipe(source; states=0:1, free, at)
    empty!(free)
    empty!(at)
    @test recipe.free === (frequency,)
    @test recipe.at === (frequency => 5.2,)
    @test isempty(recipe.overrides)
    saved = add_recipe!(device, :fixed_projection, recipe)
    copied = draft(saved)
    @test copied.free === recipe.free
    @test copied.at === recipe.at
    @test QuantumDevices.recipe_equivalent(recipe, copied)
    @test recipe.hash == copied.hash
    @test !QuantumDevices.recipe_equivalent(recipe, Recipe(source; states=0:1))
    text = repr(MIME"text/plain"(), graph(recipe))
    @test occursin("Free projection parameters", text)
    @test occursin("Projector reference values", text)
    @test_throws ArgumentError Recipe(source; free=(frequency,))
    @test_throws ArgumentError Recipe(source; states=0:1, free=(frequency,frequency))
    @test_throws ArgumentError Recipe(source; states=0:1, free=(frequency + 1,))
    @test_throws ArgumentError Recipe(source; states=0:1, at=(frequency=>5.,))
    @test_throws ArgumentError Recipe(source; states=0:1, free=(frequency,), at=(frequency=>Inf,))
    @test_throws ArgumentError Recipe(source; states=0:1, free=(frequency,), at=(frequency=>5.,frequency=>6.))
    second = Symbolics.variable(:metadata_second)
    shared = Recipe(device, [q]; interactions=[Interaction(:offset, second * op(:q,:z))], parameters=Dict(second=>0.1))
    multiple = Recipe(shared; states=0:1, free=(frequency,second), at=(second=>0.2,))
    @test isequal(multiple.at, (second=>0.2,))
    unknown = Symbolics.variable(:metadata_unknown)
    @test_throws ArgumentError Recipe(source; states=0:1, free=(unknown,))
    @test_throws ArgumentError add_interaction!(copied, Interaction(:shift, .1 * copied.inputs.upstream.operators.z))
end

@testset "prepared gate captures physical roles" begin
    @model_recipe prepared_gate_projection(q) begin
        return retain(q, 0:1)
    end
    device = QuantumDevice(:prepared_gate_roles)
    q = add_component!(device, make_qubit(:q))
    declaration = prepared_gate_projection(q)
    gate = QuantumGate(:prepared, GateRecipe(declaration; duration=1.))
    @test gate.recipe.model_recipe.inputs.q === q
    @test draft(gate.recipe).model_recipe.inputs.q === q
    captured = QuantumDevices.capture_gate(device, gate.recipe)
    @test captured.model_recipe isa Recipe
    @test captured.model_recipe.components == [:q]
    add_gate!(device, :prepared, gate)
    @test gate.recipe.model_recipe isa Symbol
    @test haskey(device.recipes, gate.recipe.model_recipe)
end
