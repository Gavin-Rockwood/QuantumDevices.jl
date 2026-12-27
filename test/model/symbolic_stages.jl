using SymbolicQuantumTheory: @procedure

@procedure replace_stage_coefficient(mode) begin
    @step substitute target => replacement
end

function stage_reference_hamiltonian(recipe)
    unit = one(first(values(recipe.operators)))
    return QuantumDevices.compile_hamiltonian(QuantumDevices.physical_terms(recipe.hamiltonian),
        recipe.operator_products,recipe.parameters,Set{Symbolics.Num}(),unit;herm_check=0)
end

@testset "unary symbolic stages keep raw leaf coordinates and solve only the final formula" begin
    d = QuantumDevice(:raw_symbolic_chain)
    variables,parameters = component_parameters(:q;frequency=1.1,amplitude=.2,curvature=.07)
    frequency,amplitude,curvature = variables["frequency"],variables["amplitude"],variables["curvature"]
    calls = Dict(:x=>0,:z=>0)
    generators = Dict{String,Function}(
        "x"=>(n -> (calls[:x]+=1; QT.sigmax())),
        "z"=>(n -> (calls[:z]+=1; QT.sigmaz())))
    operators,_ = component_operators(:q,generators)
    x,z = operators["x"],operators["z"]
    component = add_component!(d,Component(:q;variables,parameters,operators,
        operator_generators=generators,hamiltonian=frequency*z+im*amplitude*x+curvature*x^2,dimension=2))
    @test_throws ArgumentError build(d,Leaf(component=:q))
    calls[:x]=calls[:z]=0
    first_stage = Recipe(d,[component],replace_stage_coefficient;
        bindings=(target=amplitude,replacement=-im*amplitude),parameters=Dict(amplitude=>.3))
    first_model = build(d,first_stage)
    @test first_model.H ≈ 1.1QT.sigmaz()+.3QT.sigmax()+.07QT.qeye(2)
    @test first_model.operators[OperatorRef(:q,:z)] ≈ QT.sigmaz()
    @test calls == Dict(:x=>1,:z=>1)

    # The component and a later intermediate are non-Hermitian. A successful
    # final build proves neither intermediate formula was diagonalized.
    intermediate = Recipe(first_stage,replace_stage_coefficient;
        bindings=(target=amplitude,replacement=im*amplitude),parameters=Dict(frequency=>1.7))
    removed = Recipe(intermediate,replace_stage_coefficient;
        bindings=(target=curvature,replacement=0),parameters=Dict(curvature=>.2))
    final = Recipe(removed,replace_stage_coefficient;
        bindings=(target=amplitude,replacement=-im*amplitude),
        dressing_options=(trajectory=t->error("a raw leaf chain must not run a tracking ramp"),))
    calls[:x]=calls[:z]=0
    model = build(d,final;parameters=Dict(amplitude=>.4))
    @test model.H ≈ 1.7QT.sigmaz()+.4QT.sigmax()
    @test !isdiag(Matrix(model.H.data))
    @test model.operators[OperatorRef(:q,:x)] ≈ QT.sigmax()
    @test model.operators[OperatorRef(:q,:z)] ≈ QT.sigmaz()
    @test calls == Dict(:x=>1,:z=>1)
    @test collect(model.eigensystem.keys) == [(0,),(1,)]
    @test model.eigensystem.tracking.tracked
    @test haskey(model.operator_products,((OperatorRef(:q,:x),false),(OperatorRef(:q,:x),false)))
    current,path = model.recipe,()
    while true
        @test current.operators === model.operators
        @test current.operator_products === model.operator_products
        @test current.parameters[amplitude] == .4
        @test current.parameters[frequency] == 1.7
        @test current.parameters[curvature] == .2
        isnothing(current.derivation) || @test replay_derivation(model;path).matches
        isempty(current.inputs) && break
        input = only(current.inputs)
        path = (path...,first(input))
        current = last(input)
    end
    @test !ishermitian(stage_reference_hamiltonian(current))
    @test !ishermitian(stage_reference_hamiltonian(last(only(last(only(model.recipe.inputs)).inputs))))

    untracked_recipe = Recipe(removed,replace_stage_coefficient;
        bindings=(target=amplitude,replacement=-im*amplitude),dressing=false)
    untracked = build(d,untracked_recipe)
    @test !untracked.eigensystem.tracking.tracked
    @test untracked.H ≈ 1.7QT.sigmaz()+.3QT.sigmax()

    # Gate products, including an identity, cross the chain before generation.
    drive = Symbolics.variable(:raw_chain_drive)
    term = Interaction(:drive,drive*(z^0+z*x*z);defaults=Dict(drive=>0.))
    pulse = Pulse(Constant(;duration=1.);amplitude=.2)
    gate_source = draft(final)
    gate_source.overrides[amplitude] = .4
    gate = GateRecipe(gate_source;terms=[term],controls=[Control(:drive,drive,pulse;relative=false)])
    prepared = build(d,gate)
    word = ((OperatorRef(:q,:z),false),(OperatorRef(:q,:x),false),(OperatorRef(:q,:z),false))
    @test haskey(prepared.model.operator_products,word)
    @test haskey(prepared.model.operator_products,())
    @test make_hamiltonian(prepared)(nothing,.5) ≈ model.H+.2*(QT.qeye(2)+QT.sigmaz()*QT.sigmax()*QT.sigmaz())
    @test make_hamiltonian(prepared.model,gate)(nothing,.5) ≈ make_hamiltonian(prepared)(nothing,.5)
    @test_throws ArgumentError make_hamiltonian(model,gate)
end

@testset "symbolic continuation preserves composite construction coordinates and selections" begin
    d = QuantumDevice(:composite_symbolic_chain)
    left = add_component!(d,apply_correction(make_qubit(:left;frequency=1.1),.17op(:left,:x)))
    right = add_component!(d,apply_correction(make_qubit(:right;frequency=1.9),-.13op(:right,:x)))
    g = Symbolics.variable(:composite_stage_coupling)
    x,y = op(:left,:x),op(:right,:x)
    imaginary = Interaction(:imaginary,im*g*x*y;defaults=Dict(g=>.08))
    anchor = Recipe(d,[left,right];states=Dict(left=>[1,0],right=>[0,1]),interactions=[imaginary],dressing=false)
    @test_throws ArgumentError build(d,anchor)
    final = Recipe(anchor,replace_stage_coefficient;
        systems=(:left,),bindings=(target=g,replacement=-im*g),dressing_options=(nsteps=3,))
    l,r = build(d,Leaf(component=:left)),build(d,Leaf(component=:right))
    L = hcat((l.states[i].data for i in (2,1))...)
    R = hcat((r.states[i].data for i in (1,2))...)
    Xl = QT.Qobj(L'*Matrix(QT.sigmax().data)*L)
    Xr = QT.Qobj(R'*Matrix(QT.sigmax().data)*R)
    initial = QT.tensor(QuantumDevices.spectrum_operator(l.spectrum[[2,1]]),QT.qeye(2))+
        QT.tensor(QT.qeye(2),QuantumDevices.spectrum_operator(r.spectrum))
    model = build(d,final)
    @test model.H ≈ initial+.08QT.tensor(Xl,Xr)
    @test !isdiag(Matrix(model.H.data))
    @test model.operators[OperatorRef(:left,:x)] ≈ QT.tensor(Xl,QT.qeye(2))
    @test model.operators[OperatorRef(:right,:x)] ≈ QT.tensor(QT.qeye(2),Xr)
    @test Set(model.eigensystem.keys) == Set([(0,0),(0,1),(1,0),(1,1)])
    captured = last(only(model.recipe.inputs))
    @test captured.operators === model.operators
    @test captured.operator_products === model.operator_products
    @test !ishermitian(stage_reference_hamiltonian(captured))
    @test replay_derivation(model).matches
    untracked = build(d,Recipe(anchor,replace_stage_coefficient;
        systems=(:left,),bindings=(target=g,replacement=-im*g),dressing=false))
    @test !untracked.eigensystem.tracking.tracked
    @test untracked.H ≈ model.H

    ordinary = Recipe(d,[left,right];interactions=[Interaction(:real,g*x*y;defaults=Dict(g=>.08))],
        dressing_options=(nsteps=3,))
    source = build(d,ordinary)
    selected = [3,0,1]
    reduction = Recipe(ordinary;states=selected,dressing_options=(nsteps=3,))
    processed = Recipe(reduction,replace_stage_coefficient;
        systems=(:left,),bindings=(target=g,replacement=2g),dressing_options=(nsteps=3,))
    projected = build(d,processed)
    indices = [1,2,4] # A pure numerical projection sorts its selected energy levels.
    P = hcat((source.states[i].data for i in indices)...)
    word = ((OperatorRef(:left,:x),false),(OperatorRef(:right,:x),false))
    full = source.H+.08source.operator_products[word]
    @test Matrix(projected.H.data) ≈ P'*Matrix(full.data)*P
    @test Matrix(projected.operator_products[word].data) ≈ P'*Matrix(source.operator_products[word].data)*P
    @test Set(projected.eigensystem.keys) == Set(source.eigensystem.keys[indices])
    @test last(only(projected.recipe.inputs)).operators === projected.operators

    # Selection on the symbolic stage itself is a numerical boundary, retaining
    # request order rather than the pure-projection stage's sorted order.
    local_selection = Recipe(ordinary,replace_stage_coefficient;states=selected,
        systems=(:left,),bindings=(target=g,replacement=2g),dressing_options=(nsteps=3,))
    local_model = build(d,local_selection)
    Q = hcat((source.states[i].data for i in (4,1,2))...)
    @test Matrix(local_model.H.data) ≈ Q'*Matrix(full.data)*Q
    @test norm(local_model.H-projected.H) > .1
end
