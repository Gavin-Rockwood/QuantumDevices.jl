using SymbolicQuantumTheory: @procedure

@procedure qd_exchange_only(l, r) begin
    @step expand
    @step set_zero (l.a*r.a) (l.a'*r.a') exact=true
end

@procedure qd_remove_exchange(l, r) begin
    @step expand
    @step set_zero (l.a'*r.a) (l.a*r.a') exact=true
end

@procedure qd_remove_left_energy(l) begin
    @step expand
    @step set_zero (l.n) exact=true
end

@testset "symbolic stages alternate with numerical reductions" begin
    d = QuantumDevice(:procedure_pair)
    left = add_component!(d,make_resonator(:left;frequency=1.2,dimension=3))
    right = add_component!(d,make_resonator(:right;frequency=1.7,dimension=3))
    a, b = left.operators["a"], right.operators["a"]
    g = Symbolics.variable(:procedure_coupling)
    coupling = Interaction(:coupling,g*(a+a')*(b+b');defaults=Dict(g=>.08))
    options = (nsteps=3,)
    full = Recipe(d,[left,right];interactions=[coupling],dressing_options=options)
    exchange = Recipe(d,[left,right],qd_exchange_only;systems=(:left,:right),
        assumptions=("weak pair coupling",),interactions=[coupling],dressing_options=options)
    result = derive(d,exchange)
    @test result.history !== nothing
    @test length(result.inputs) == 2
    @test derive(d,exchange).history !== result.history
    @test isequal(get_hamiltonian(d,exchange),result.expanded)
    @test isnothing(derive(d,full).history)
    A = QT.tensor(QT.destroy(3),QT.qeye(3))
    B = QT.tensor(QT.qeye(3),QT.destroy(3))
    H0 = 1.2QT.tensor(QT.num(3),QT.qeye(3)) + 1.7QT.tensor(QT.qeye(3),QT.num(3))
    Hexchange = H0 + .08*(A'*B+A*B')
    Hfull = H0 + .08*(A+A')*(B+B')
    model = build(d,exchange)
    @test model.H ≈ Hexchange
    @test build(d,full).H ≈ Hfull
    @test abs(Matrix(model.H.data)[1,5]) < 1e-13
    @test abs(Matrix(Hfull.data)[1,5]) > .07
    @test replay_derivation(model).matches
    @test isequal(get_hamiltonian(model),result.expanded)
    @test get_hamiltonian(model.recipe) === model.hamiltonian

    # A symbolic stage is diagonalized and truncated before the next symbolic
    # stage acts in the retained numerical basis using complete cached words.
    selected = [0,3,4]
    reduction = Recipe(exchange;states=selected,dressing_options=options)
    reduced = build(d,reduction)
    downstream = Recipe(reduction,qd_remove_left_energy;systems=(:left,),dressing_options=options)
    final = build(d,downstream)
    P = hcat((model.states[i+1].data for i in selected)...)
    @test Matrix(final.H.data) ≈ P'*Matrix((Hexchange-1.2QT.tensor(QT.num(3),QT.qeye(3))).data)*P
    @test norm(final.H-reduced.H) > .01
    word = ((OperatorRef(:left,:a),true),(OperatorRef(:right,:a),false))
    @test Matrix(final.operator_products[word].data) ≈ P'*Matrix((A'*B).data)*P
    projected_factors = final.operators[OperatorRef(:left,:a)]'*final.operators[OperatorRef(:right,:a)]
    @test norm(final.operator_products[word]-projected_factors) > 1e-4
    @test Set(final.eigensystem.keys) == Set(reduced.eigensystem.keys)
    @test Set(final.eigensystem.components) == Set((:left,:right))
    @test replay_derivation(final).matches
    root_alias = first(QuantumDevices.recipe_inputs(final.recipe.definition)).name
    reduction_record = last(only(final.recipe.inputs))
    exchange_alias = first(QuantumDevices.recipe_inputs(reduction_record.definition)).name
    @test replay_derivation(final;path=(root_alias,exchange_alias)).matches
    @test isnothing(reduction_record.derivation)
    @test_throws ArgumentError replay_derivation(final;path=(root_alias,))

    gate = GateRecipe(exchange;duration=1.)
    prepared = build(d,gate)
    @test make_hamiltonian(model,gate) ≈ model.H
    @test make_hamiltonian(prepared) ≈ model.H
    altered = Recipe(d,[left,right],qd_remove_left_energy;systems=(:left,),interactions=[coupling],dressing_options=options)
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(altered;duration=1.))
    @test_throws ArgumentError QuantumGate(:left,gate)+QuantumGate(:right,GateRecipe(altered;duration=1.))
    changed_context = QuantumDevice(:changed_procedure_input)
    changed_left = Component(:left;variables=left.variables,parameters=left.parameters,
        operators=left.operators,operator_generators=left.operator_generators,
        hamiltonian=2*left.hamiltonian,dimension=3)
    add_component!(changed_context,changed_left)
    add_component!(changed_context,right)
    @test_throws ArgumentError make_hamiltonian(model,gate;device=changed_context)
    @test make_hamiltonian(model,gate;device=d) ≈ model.H
    frequency = left.variables["ν"]
    @test_throws ArgumentError make_hamiltonian(final,[frequency])
    pulse = Pulse(Constant(;duration=1.);amplitude=.1)
    @test_throws ArgumentError build(d,GateRecipe(downstream;controls=[Control(:removed,frequency,pulse)]))
    frequency = left.variables["ν"]
    voltage_map = ControlMap(:energy;input=:voltage,output=frequency,points=[0.,1.],values=[0.,1.])
    eliminated = Recipe(d,[left,right],qd_remove_left_energy;systems=(:left,),
        interactions=[coupling],control_maps=[voltage_map])
    @test_throws ArgumentError build(d,GateRecipe(eliminated;controls=[Control(:frequency,frequency,pulse)]))
    @test_throws ArgumentError build(d,GateRecipe(eliminated;controls=[Control(:voltage,ControlInput(:energy,:voltage),pulse;relative=false)]))
    analysis = Recipe(d,[left,right],qd_exchange_only;systems=(:left,:right),mode=:analysis,interactions=[coupling])
    @test derive(d,analysis).history !== nothing
    calls = Ref(0)
    originals = Dict(left.operator_generators)
    for (name,generator) in originals
        left.operator_generators[name] = n -> (calls[] += 1; generator(n))
    end
    try
        @test_throws ArgumentError build(d,analysis)
        @test calls[] == 0
    finally
        for (name,generator) in originals
            left.operator_generators[name] = generator
        end
    end
end

@procedure qd_named_coefficients(mode) begin
    @step parameterize first_name => mode.n
    @step parameterize second_name => mode.n
end

@testset "named procedure coefficients preserve physical controls" begin
    d = QuantumDevice(:named_coefficients)
    resonator = add_component!(d,make_resonator(:mode;frequency=2.,dimension=2))
    physical = resonator.variables["ν"]
    first_name,second_name = Symbolics.variable.((:named_first,:named_second))
    recipe = Recipe(d,[resonator],qd_named_coefficients;systems=(:mode,),bindings=(;first_name,second_name))
    model = build(d,recipe)
    @test model.H ≈ 2QT.num(2)
    @test length(model.recipe.derivation.definitions) == 2
    @test QuantumDevices.refs(model.hamiltonian,:param) == Set([physical])
    @test QuantumDevices.refs(model.recipe.derivation.output,:param) == Set([second_name])
    @test replay_derivation(model).matches
    numerical = Recipe(recipe;states=0:0,dressing=false)
    @test build(d,numerical).spectrum ≈ [0.]
    @test_throws ArgumentError make_hamiltonian(model,[second_name])
    @test make_hamiltonian(model,[physical];auto_time_dependence=false)(Dict(physical=>2.7),0.) ≈ 2.7QT.num(2)
    pulse = Pulse(Constant(;duration=1.);amplitude=.3)
    gate = GateRecipe(recipe;controls=[Control(:frequency,physical,pulse;relative=true)])
    @test make_hamiltonian(model,gate)(nothing,.5) ≈ 2.3QT.num(2)
end

@procedure qd_rescale_charge_energy(mode) begin
    @step substitute charging => 2*charging
end

@testset "default transmon charge basis precedes retained-level derivation" begin
    d = QuantumDevice(:default_charge_basis)
    EC, EJ = .25, 18.
    transmon = add_component!(d,make_transmon(:q,EC,EJ))
    @test transmon.dimension == 101
    charge = QT.num(101)-50
    jump = QT.tunneling(101,1)
    @test diag(charge.data) == collect(-50:50)
    reference = 4EC*charge^2-EJ*jump/2
    charge_model = build(d,Leaf(component=:q))
    @test size(charge_model.H) == (101,101)
    @test charge_model.H ≈ reference
    for (energy,ket) in zip(charge_model.spectrum[1:3],charge_model.states[1:3])
        @test reference*ket ≈ energy*ket
    end

    # Retention follows charge-basis diagonalization; no constructor-level
    # truncation changes the physical operators used by later symbolic stages.
    retained_recipe = Recipe(d,[transmon];states=Dict(transmon=>0:2),dressing=false)
    retained = build(d,retained_recipe)
    @test size(retained.H) == (3,3)
    @test retained.spectrum ≈ charge_model.spectrum[1:3]
    @test retained_recipe.inputs.q.recipe.dimension == 101
    @test retained_recipe.states[:q] == [0,1,2]
    P = hcat((ket.data for ket in charge_model.states[1:3])...)
    @test Matrix(retained.H.data) ≈ P'*Matrix(reference.data)*P

    effective_recipe = Recipe(retained_recipe,qd_rescale_charge_energy;systems=(:q,),
        bindings=(charging=transmon.variables["EC"],),dressing=false)
    @test derive(d,effective_recipe).history !== nothing
    effective = build(d,effective_recipe)
    @test size(effective.H) == (3,3)
    @test Matrix(effective.H.data) ≈ P'*Matrix((8EC*charge^2-EJ*jump/2).data)*P
    square = ((OperatorRef(:q,:charge),false),(OperatorRef(:q,:charge),false))
    projected_square = effective.operator_products[square]
    @test Matrix(projected_square.data) ≈ P'*Matrix((charge^2).data)*P
    @test norm(projected_square-effective.operators[OperatorRef(:q,:charge)]^2) > 1e-3

    # The opposite order derives in the full construction space before the
    # numerical stage selects the new Hamiltonian's lowest three eigenstates.
    symbolic = Recipe(d,[transmon],qd_rescale_charge_energy;systems=(:q,),
        bindings=(charging=transmon.variables["EC"],),dressing=false)
    @test derive(d,symbolic).history !== nothing
    numerical = Recipe(symbolic;states=0:2,dressing=false)
    after_symbolic = build(d,numerical)
    @test size(after_symbolic.H) == (3,3)
    @test after_symbolic.spectrum ≈ real.(QT.eigenenergies(8EC*charge^2-EJ*jump/2))[1:3]
    symbolic_capture = last(only(after_symbolic.recipe.inputs))
    @test size(symbolic_capture.operators[OperatorRef(:q,:charge)]) == (101,101)
    @test get_hamiltonian(symbolic_capture) === symbolic_capture.hamiltonian

    # The tunable constructor and an ordinary recipe capture retain the same
    # default construction dimension without building a second physical model.
    tunable_device = QuantumDevice(:default_tunable_capture)
    tunable = add_component!(tunable_device,make_flux_tunable_transmon(:f,EC,EJ))
    @test tunable.dimension == 101
    tunable_recipe = Recipe(tunable_device,[tunable];states=Dict(tunable=>0:2),dressing=false)
    captured = QuantumDevices.snapshot_recipe(tunable_device,tunable_recipe)
    @test captured.inputs.f.recipe.dimension == 101
    @test captured.states[:f] == [0,1,2]
    @test isnothing(captured.procedure)
end
