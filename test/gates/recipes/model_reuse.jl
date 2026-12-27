@testset "cached model gates and relative controls" begin
    d = QuantumDevice(:cached_gate)
    q = add_component!(d,make_flux_tunable_transmon(:q,.25,18;d=.1,dimension=7))
    flux = q.variables["flux"]
    recipe = Recipe(d,[q];states=Dict(q=>0:2))
    pulse = Pulse(GaussianZero(.3;duration=2);duration=2,amplitude=.04,delay=1,offset=0)
    gate = GateRecipe(recipe;controls=[Control(:flux,flux,pulse;relative=true)])
    @test gate.controls[1].pulse.offset==0
    @test gate.controls[1].relative===true
    @test pulse(0)==0
    @test_throws ArgumentError Pulse(Constant(;duration=1);duration=1,offset=flux+1)
    @test_throws ArgumentError Pulse(Constant(;duration=1);duration=1,amplitude=flux)
    @test_throws ArgumentError Pulse(Constant(;duration=flux);duration=flux)
    @test calibration_parameters(pulse)["offset"][2]==0
    for value in (.12,.23)
        model = build(d,recipe;parameters=Dict(flux=>value))
        prepared = build(d,gate;parameters=Dict(flux=>value))
        actual = make_hamiltonian(model,gate)
        expected = make_hamiltonian(prepared)
        for t in (0.,1.,1.3,2.,3.,4.)
            @test actual(nothing,t) ≈ expected(nothing,t)
        end
        @test check_endpoints(model,gate;atol=1e-14)
        @test check_endpoints(prepared;atol=1e-14)
        @test gate.controls[1].pulse.offset==0
        @test make_hamiltonian(model,draft(prepared.recipe))(nothing,1.5) ≈ actual(nothing,1.5)
        equivalent = Recipe(d,[q];states=Dict(q=>0:2),dressing_options=(thread_count=2,))
        equivalent_gate = GateRecipe(equivalent;controls=gate.controls)
        @test make_hamiltonian(model,equivalent_gate)(nothing,1.5) ≈ actual(nothing,1.5)
        @test make_hamiltonian(model,QuantumGate(:working,gate))(nothing,1.5) ≈ actual(nothing,1.5)
        wrong = Recipe(d,[q];states=Dict(q=>0:2),parameters=Dict(flux=>.45))
        @test_throws ArgumentError make_hamiltonian(model,GateRecipe(wrong;controls=gate.controls))
        @test_throws ArgumentError make_hamiltonian(model,GateRecipe(:named;controls=gate.controls))
        @test make_hamiltonian(model,GateRecipe(recipe;duration=1)) ≈ make_hamiltonian(model)
        n = recipe.inputs.q.operators.charge
        drive = Symbolics.variable(:cached_drive)
        gate_recipe = draft(recipe)
        gate_recipe.overrides[drive] = 0.
        term = Interaction(:drive,drive*gate_recipe.inputs.q.operators.charge)
        driven = GateRecipe(gate_recipe;terms=[term],controls=[Control(:drive,drive,Pulse(Constant(;duration=1);duration=1,amplitude=.02))])
        @test make_hamiltonian(model,driven)(nothing,.5) ≈ make_hamiltonian(build(d,driven;parameters=Dict(flux=>value)))(nothing,.5)
        square_recipe = draft(recipe)
        square_recipe.overrides[drive] = .03
        square = Interaction(:square,drive*square_recipe.inputs.q.operators.charge^3)
        squaregate = GateRecipe(square_recipe;terms=[square],duration=1)
        @test_throws ArgumentError make_hamiltonian(model,squaregate)
        projected = build(d,squaregate;parameters=Dict(flux=>value))
        @test make_hamiltonian(projected.model,squaregate) ≈ make_hamiltonian(projected)
        conflict = draft(recipe)
        conflict.overrides[flux] = .9
        @test_throws ArgumentError make_hamiltonian(model,GateRecipe(conflict;duration=1))
        @test_throws ArgumentError Pulse(Constant(;duration=1);duration=1,offset=flux)
        sequence = PulseSequence(Pulse(Constant(;duration=1);duration=1,offset=0,amplitude=0),
            Pulse(Constant(;duration=1);duration=1,delay=2,offset=0,amplitude=0);delay=1,offset=0)
        seqgate = GateRecipe(recipe;controls=[Control(:flux,flux,sequence;relative=true)])
        seq = make_hamiltonian(model,seqgate)
        for t in (0.,1.,2.,3.,4.,5.,6.)
            @test seq(nothing,t) ≈ make_hamiltonian(model)
        end
        @test check_endpoints(model,seqgate)
        @test CalibrationProblem(prepared,["flux/offset"],Matrix{ComplexF64}(I,3,3)).paths==("flux/offset",)
        problem = CalibrationProblem(prepared,["flux/amplitude"],Matrix{ComplexF64}(I,3,3))
        candidate = QuantumDevices._update_gate_pulses(prepared.recipe,["flux/amplitude"=>.02])
        @test candidate.controls[1].pulse.offset==0
        @test candidate.controls[1].relative===true
        @test make_hamiltonian(model,candidate)(nothing,0) ≈ make_hamiltonian(model)
        mktempdir() do directory
            path = joinpath(directory,"pulse.jld2")
            save_pulse(path,sequence)
            restored = load_pulse(path)
            @test restored.offset==0
            @test restored.pulses[1].offset==0
            contextpath = joinpath(directory,"gate.jld2")
            QuantumDevices.JLD2.jldsave(contextpath;prepared)
            copy = QuantumDevices.JLD2.load(contextpath,"prepared")
            @test copy.recipe.controls[1].pulse.offset==0
            @test copy.recipe.controls[1].relative===true
            @test make_hamiltonian(copy)(nothing,1.5) ≈ actual(nothing,1.5)
            @test make_hamiltonian(copy.model,copy.recipe)(nothing,1.5) ≈ actual(nothing,1.5)
        end
    end
    # An explicit downstream assignment masks a different upstream declaration.
    leaf = Leaf(component=:q,parameters=Dict(flux=>.1))
    parent = Recipe(d,[q];inputs=(upstream=leaf,),states=Dict(:upstream=>0:2),parameters=Dict(flux=>.2))
    model = build(d,parent)
    compatible = draft(parent)
    compatible.inputs.upstream.recipe.overrides[flux] = .3
    @test make_hamiltonian(model,GateRecipe(compatible;duration=1)) ≈ make_hamiltonian(model)
    empty!(compatible.overrides)
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(compatible;duration=1))
    different = Recipe(d,[q];states=Dict(q=>[0,2]))
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(different;duration=1))
    # Other parameter baselines must be supplied as numerical pulse offsets.
    model = build(d,recipe;parameters=Dict(flux=>.2))
    other = q.variables["EC"]
    cross = GateRecipe(recipe;controls=[Control(:flux,flux,Pulse(Constant(;duration=1);duration=1,amplitude=0,offset=model.parameters[other]);relative=false)])
    @test make_hamiltonian(model,cross)(nothing,.5) ≈ make_hamiltonian(model,[flux])(Dict(flux=>(t->model.parameters[other])),.5)
    @test_throws ArgumentError Pulse(Constant(;duration=1),1.;duration=1,offset=.2im)
end

@testset "reuse never invokes generators and preserves adjoints" begin
    device = QuantumDevice(:no_rebuild)
    q = add_component!(device,make_qubit(:q))
    calls = Ref(0)
    generator = (n -> begin
        calls[] += 1
        QT.sigmam()
    end)
    recipe = Leaf(component=:q,generators=Dict(OperatorRef(:q,:x)=>generator))
    amplitude = Symbolics.variable(:reuse_complex_drive)
    gate_recipe = draft(recipe)
    gate_recipe.overrides[amplitude] = 0.
    quadrature = Symbolics.variable(:reuse_imaginary_drive)
    gate_recipe.overrides[quadrature] = 0.
    z = amplitude + im*quadrature
    term = Interaction(:complex,z*op(:q,:x)+adjoint(z*op(:q,:x)))
    pulse = Pulse(Constant(;duration=1);duration=1,amplitude=.03)
    imaginary = Pulse(Constant(;duration=1);duration=1,amplitude=.02)
    gate = GateRecipe(gate_recipe;terms=[term],controls=[Control(:drive,amplitude,pulse),Control(:quadrature,quadrature,imaginary)])
    prepared = build(device,gate)
    count = calls[]
    actual = make_hamiltonian(prepared.model,gate)
    @test calls[] == count
    @test actual(nothing,.5) ≈ make_hamiltonian(prepared)(nothing,.5)
    @test actual(nothing,.5) ≈ prepared.model.H + (.03+.02im)*QT.sigmam() + (.03-.02im)*QT.sigmam()'
    @test calls[] == count
    missing = Interaction(:missing,amplitude*op(:q,:x)*adjoint(op(:q,:x)))
    @test_throws ArgumentError make_hamiltonian(prepared.model,GateRecipe(gate_recipe;terms=[missing],duration=1))
    incomplete = Interaction(:incomplete,amplitude*op(:q,:x))
    @test_throws ArgumentError make_hamiltonian(prepared.model,GateRecipe(recipe;terms=[incomplete],controls=[Control(:drive,amplitude,pulse)]))
    @test calls[] == count
end

@testset "reuse compares scoped interactions and upstream choices" begin
    d = QuantumDevice(:reuse_tree)
    a = add_component!(d,make_qubit(:a))
    b = add_component!(d,make_qubit(:b))
    interaction = Interaction(:coupling,.01*op(:a,:x)*op(:b,:x))
    recipe = Recipe(d,[a,b];interactions=[interaction])
    model = build(d,recipe)
    equivalent = Recipe(d,[a,b];interactions=[interaction])
    @test make_hamiltonian(model,GateRecipe(equivalent;duration=1)) ≈ make_hamiltonian(model)
    changed = Recipe(d,[a,b];interactions=[Interaction(:coupling,.02*op(:a,:x)*op(:b,:x))])
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(changed;duration=1))
    altered = Recipe(d,[a,b];interactions=[interaction],dressing_options=(nsteps=3,))
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(altered;duration=1))
    scoped = Interaction(:extra,.01*equivalent.inputs.a.operators.x*equivalent.inputs.b.operators.x)
    with_extra = GateRecipe(equivalent;terms=[scoped],duration=1)
    @test make_hamiltonian(model,with_extra) ≈ make_hamiltonian(build(d,with_extra))
    foreign = Interaction(:foreign,.01*recipe.inputs.a.operators.x)
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(equivalent;terms=[foreign],duration=1))
    upstream = Recipe(d,[a,b];inputs=(pair=recipe,),states=Dict(:pair=>[0,1]))
    nestedmodel = build(d,upstream)
    @test make_hamiltonian(nestedmodel,GateRecipe(draft(upstream);duration=1)) ≈ make_hamiltonian(nestedmodel)
    different_upstream = Recipe(d,[a,b];inputs=(pair=changed,),states=Dict(:pair=>[0,1]))
    @test_throws ArgumentError make_hamiltonian(nestedmodel,GateRecipe(different_upstream;duration=1))
    other_order = Recipe(d,[b,a];interactions=[interaction])
    @test_throws ArgumentError make_hamiltonian(model,GateRecipe(other_order;duration=1))
end

@testset "reuse inherits captured construction dimensions" begin
    device = QuantumDevice(:reuse_dimensions)
    add_component!(device, make_resonator(:r; dimension = 4))
    calls = Ref(0)
    generator = n -> begin
        calls[] += 1
        return QT.destroy(n)
    end
    generators = Dict(OperatorRef(:r, :a) => generator)
    raw = Leaf(component = :r, generators = generators)
    model = build(device, raw)
    count = calls[]
    @test count > 0
    @test model.recipe.definition.dimension == 4
    @test graph(model.recipe).root.dimension == 4
    for dimension in (nothing, 4)
        request = Leaf(component = :r, dimension = dimension, generators = generators)
        gate = GateRecipe(request; duration = 1)
        @test make_hamiltonian(model, gate) ≈ make_hamiltonian(model)
        @test check_endpoints(model, gate)
        @test calls[] == count
    end
    incompatible = Leaf(component = :r, dimension = 6, generators = generators)
    @test_throws "leaf r requests dimension 6, captured dimension is 4" make_hamiltonian(
        model, GateRecipe(incompatible; duration = 1))
    other_owner = Leaf(component = :other, generators = Dict(OperatorRef(:other, :a) => generator))
    @test_throws "leaf component differs" make_hamiltonian(model, GateRecipe(other_owner; duration = 1))
    other_generator = Leaf(component = :r,
        generators = Dict(OperatorRef(:r, :a) => (n -> QT.destroy(n))))
    @test_throws "generator for" make_hamiltonian(model, GateRecipe(other_generator; duration = 1))
    @test calls[] == count

    nested = Combine(inputs = [Input(:mode, raw, [0, 1])])
    nested_model = build(device, nested)
    count = calls[]
    @test isnothing(nested.inputs[1].recipe.dimension)
    @test graph(nested_model.recipe).root.dimension == 2
    @test only(graph(nested_model.recipe).root.edges).child.dimension == 4
    nested_gate = GateRecipe(nested; duration = 1)
    @test make_hamiltonian(nested_model, nested_gate) ≈ make_hamiltonian(nested_model)
    @test check_endpoints(nested_model, nested_gate)
    @test calls[] == count

    # A live default is only consulted when the caller supplies the device.
    device.components[:r] = make_resonator(:r; dimension = 6)
    @test make_hamiltonian(model, GateRecipe(raw; duration = 1)) ≈ make_hamiltonian(model)
    @test_throws "leaf r requests dimension 6, captured dimension is 4" make_hamiltonian(
        model, GateRecipe(raw; duration = 1); device = device)
    @test_throws "leaf r requests dimension 6, captured dimension is 4" make_hamiltonian(
        nested_model, nested_gate; device = device)
    @test calls[] == count

    # Historical stored definitions may not record a construction dimension.
    historical = ResolvedRecipe(raw, model.parameters, Pair{Symbol,ResolvedRecipe}[], Val(:stored))
    @test isnothing(historical.definition.dimension)
    @test isnothing(QuantumDevices._check_reuse_recipe(raw, historical))
    explicit = Leaf(component = :r, dimension = 4, generators = generators)
    @test_throws ArgumentError QuantumDevices._check_reuse_recipe(explicit, historical)
    @test calls[] == count
end
