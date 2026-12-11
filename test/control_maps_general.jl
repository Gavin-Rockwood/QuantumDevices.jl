# General responses use owned numeric storage and the existing physical routing path.
@testset "General sampled and function control maps" begin
    x,y = Symbolics.variable.((:general_x,:general_y))
    points, values = [-1.,0.,1.], [.4,.1,.3]
    sampled = ControlMap(:sampled;input=:v,output=x,points,values)
    points[1] = -9
    values[2] = 9
    @test map_values(sampled,(-1.,)) == (.4,)
    @test map_values(sampled,(1.,)) == (.3,)
    @test only(map_values(sampled,(-.5,))) ≈ .25
    @test_throws DomainError map_values(sampled,(1.1,))
    @test_throws ArgumentError ControlMap(:bad;input=:v,output=x,points=[0.,0.],values=[0.,1.])
    @test_throws ArgumentError ControlMap(:bad;input=:v,output=x,points=[0.,1.],values=[0.,Inf])
    @test_throws ArgumentError ControlMap(:bad;input=:v,output=x,points=[0.,1.],values=[0.,1.],interpolation=:cubic)
    @test_throws ArgumentError ControlMap(:bad;input=:v,output=x,points=[0.,1.],values=[0.,1.],extrapolation=:linear)
    @test PolynomialResponse([.2])(.7,nothing) == .2
    @test PolynomialResponse([.1,.3,.2])(.5,nothing) ≈ .3
    @test_throws ArgumentError PolynomialResponse(Float64[])
    @test_throws ArgumentError PolynomialResponse([NaN])
    coefficients = [.1,.3,.2]
    owned_polynomial = PolynomialResponse(coefficients)
    coefficients[1] = 9.
    @test owned_polynomial(.5,nothing) ≈ .3
    backing = sampled.inputs.items
    backing[1] = :changed
    @test only(sampled.inputs) === :v
    @test isequal(sampled.inputs,[:v])
    @test hash(sampled.inputs) == hash([:v])
    quadratic = ControlMap(:poly,PolynomialResponse([.1,.3,.2]);input=:v,output=x)
    @test only(map_values(quadratic,(.5,))) ≈ .3
    @test_throws ArgumentError ControlMap(:bad,PolynomialResponse([1.]);input=:v,output=x,parameters=[1.])

    f = (v,p) -> p[1]+p[2]*v^2
    parameters = Real[.1,.2]
    function_map = ControlMap(:function,f;input=:v,output=x,parameters,
        input_bounds=(-1.,1.),output_bounds=(.1,.31))
    parameters[1] = 7
    @test only(map_values(function_map,(.5,))) ≈ .15
    @test map_values(function_map,(-1.,)) == map_values(function_map,(1.,))
    @test check_control_map(function_map,(0.,)) == (.1,)
    @test_throws DomainError map_values(function_map,(1.01,))
    @test_throws ArgumentError map_values(function_map,(Inf,))
    @test_throws ArgumentError map_values(function_map,(.1,.2))
    @test_throws Base.CanonicalIndexError setindex!(function_map.response.parameters,8.,1)
    @test_throws DomainError map_values(ControlMap(:bounded,(v,p)->v;input=:v,output=x,output_bounds=(0.,1.)),(-.1,))
    @test_throws ArgumentError ControlMap(:bad,f;input=:v,output=x,inputs=[:v],parameters=[1.,2.])
    @test_throws ArgumentError ControlMap(:bad,f;inputs=[:a,:a],outputs=[x],parameters=[1.,2.])
    @test_throws ArgumentError ControlMap(:bad,f;input=:v,output=x+y,parameters=[1.,2.])
    @test_throws ArgumentError ControlMap(:bad,f;input=:v,output=x,input_bounds=(1.,0.),parameters=[1.,2.])
    @test_throws ArgumentError ControlMap(:bad,3;input=:v,output=x)
    @test_throws ArgumentError ControlMap(:bad,f;input=:v,output=x,parameters=[NaN])
    captured = [1.]
    @test_throws ArgumentError ControlMap(:bad,(v,p)->captured[1]*v;input=:v,output=x)
    enabled = true
    flagged = ControlMap(:flag,(v,p)->enabled ? v : 0.;input=:v,output=x)
    @test map_values(flagged,(.2,)) == (.2,)
    throwing = (v,p) -> error("response executed")
    pure = ControlMap(:pure,throwing;input=:v,output=x)
    equal = ControlMap(:pure,throwing;input=:v,output=x)
    @test isequal(pure,equal)
    @test hash(pure) == hash(equal)
    @test_throws ErrorException map_values(pure,(0.,))
    @test_throws ArgumentError map_values(ControlMap(:bad,(v,p)->NaN;input=:v,output=x),(0.,))
    @test_throws ArgumentError map_values(ControlMap(:bad,(v,p)->[v];input=:v,output=x),(0.,))
    @test_throws Base.CanonicalIndexError map_values(ControlMap(:readonly,(v,p)->(v[1]=1.);inputs=[:a],outputs=[x]),(0.,))
    @test_throws ArgumentError map_values(ControlMap(:width,(v,p)->[v[1]];inputs=[:a],outputs=[x,y]),(0.,))
    @test_throws ArgumentError map_values(ControlMap(:shape,(v,p)->Tuple(v);inputs=[:a],outputs=[x]),(0.,))

    longer = ControlMap(:sampled;input=:v,output=x,points=[-1.,0.,.5,1.],values=[.4,.1,.2,.3])
    @test typeof(sampled) === typeof(longer)
    @test typeof(quadratic) === typeof(ControlMap(:poly,PolynomialResponse([.1]);input=:v,output=x))
    @test typeof(function_map) === typeof(ControlMap(:other,f;inputs=[:a,:b],outputs=[x,y],parameters=[.1,.2,.3]))
    @test typeof(function_map) === typeof(ControlMap(:other,f;input=:v,output=x,parameters=[.1]))
end

@testset "General control map physical routing and capture" begin
    QD = QuantumDevices
    device = QuantumDevice(:general_physics)
    q = add_component!(device,make_flux_tunable_transmon(:q,.25,12.;d=.15,flux=.12,dimension=7))
    flux = q.variables["flux"]
    map = ControlMap(:line,PolynomialResponse([.02,.4,.2]);input=:voltage,output=flux)
    add_control_map!(device,map)
    recipe = Recipe(device,[q];states=Dict(:q=>0:2))
    @test recipe.control_maps[:line] == map
    pulse = Pulse(Constant(;duration=.2);amplitude=.1,offset=.2,delay=.05)
    gate = GateRecipe(recipe;controls=[Control(:voltage,ControlInput(:line,:voltage),pulse;relative=false)])
    prepared = build(device,gate)
    H = make_hamiltonian(prepared)
    # Voltage is .2 outside the pulse and .3 inside; outputs are absolute flux.
    directpulse = Pulse(Constant(;duration=.2);amplitude=.05,offset=.108,delay=.05)
    direct = GateRecipe(recipe;controls=[Control(:flux,flux,directpulse;relative=false)])
    directH = make_hamiltonian(prepared.model,direct)
    for t in (0.,.1,.4)
        @test H(t).data ≈ directH(t).data atol=1e-11
    end
    equal_recipe = Recipe(device,[q];states=Dict(:q=>0:2),control_maps=[ControlMap(:line,PolynomialResponse([.02,.4,.2]);input=:voltage,output=flux)])
    @test QD.recipe_equivalent(recipe,equal_recipe)
    @test hash(recipe.control_maps[:line]) == hash(equal_recipe.control_maps[:line])
    merged = QD._capture_recipe_maps(nothing,[(;recipe),(;recipe=equal_recipe)],[],[:q])
    @test merged[:line] == map
    first_gate = QuantumGate(:first,gate)
    equal_gate = QuantumGate(:equal,GateRecipe(equal_recipe;controls=gate.controls))
    @test (first_gate+equal_gate).model_recipe.control_maps[:line] == map
    bounded = ControlMap(:limited,PolynomialResponse([.02,.4,.2]);input=:voltage,output=flux,input_bounds=(0.,.25))
    bounded_recipe = Recipe(device,[q];states=Dict(:q=>0:2),control_maps=[bounded])
    bounded_gate = GateRecipe(bounded_recipe;controls=[Control(:voltage,ControlInput(:limited,:voltage),pulse;relative=false)])
    boundedH = make_hamiltonian(prepared.model,bounded_gate)
    @test boundedH(0.).data ≈ directH(0.).data
    @test_throws DomainError boundedH(.1)
    changed = Recipe(device,[q];states=Dict(:q=>0:2),control_maps=[ControlMap(:line,PolynomialResponse([.03,.4,.2]);input=:voltage,output=flux)])
    @test_throws ArgumentError QD._capture_recipe_maps(nothing,[(;recipe),(;recipe=changed)],[],[:q])
    changed_gate = QuantumGate(:changed,GateRecipe(changed;controls=gate.controls))
    @test_throws ArgumentError first_gate+changed_gate

    cross_device = QuantumDevice(:general_cross)
    a = add_component!(cross_device,make_qubit(:a;frequency=.1))
    b = add_component!(cross_device,make_qubit(:b;frequency=.2))
    x,y = a.variables["ν"],b.variables["ν"]
    response = (v,p) -> [p[1]+v[1]+.2v[2],p[2]+.3v[1]+v[2]]
    cross = ControlMap(:cross,response;inputs=[:left,:right],outputs=[x,y],parameters=[.01,.02])
    add_control_map!(cross_device,cross)
    combined = Recipe(cross_device,[a,b])
    p = Pulse(Constant(;duration=.1);amplitude=.1)
    controls = [Control(:left,ControlInput(:cross,:left),p;relative=false),Control(:right,ControlInput(:cross,:right),p;relative=false)]
    cross_prepared = build(cross_device,GateRecipe(combined;controls))
    bindings = QD._compile_gate_bindings(cross_prepared.recipe,cross_prepared.parameters,())
    @test bindings[x](nothing,.05) ≈ .13
    @test bindings[y](nothing,.05) ≈ .15
    @test_throws ArgumentError build(cross_device,GateRecipe(combined;controls=controls[1:1]))
    @test_throws ArgumentError GateRecipe(combined;controls=[controls[1],Control(:duplicate,ControlInput(:cross,:left),p;relative=false)])
    @test_throws ArgumentError make_hamiltonian(cross_prepared.model,GateRecipe(combined;controls=[controls;Control(:direct,x,p)]))
    @test_throws ArgumentError Recipe(cross_device,[a];control_maps=[cross])
end

@testset "General control map built-in persistence" begin
    QD = QuantumDevices
    device = QuantumDevice(:general_storage)
    q = add_component!(device,make_qubit(:q;frequency=.1))
    x = q.variables["ν"]
    sampled = ControlMap(:sampled;input=:v,output=x,points=Real[0.,.5,1.],values=Real[.1,.2,.4])
    polynomial = ControlMap(:polynomial,PolynomialResponse(Real[.1,.2,.1]);input=:v,output=x)
    fields = (;name=:malformed,inputs=[:v],outputs=[x],input_bounds=nothing,output_bounds=nothing,metadata=(;),
        response=(;kind=:sampled,version=1,points=0.,values=[.1,.2]))
    @test_throws ArgumentError QD._restore_general_control_map(fields,nothing,"test";version=1)
    @test_throws ArgumentError QD._restore_general_control_map((;fields...,response=(;kind=:sampled,version=1,points=[0.,1.],values=.2)),nothing,"test";version=1)
    @test_throws ArgumentError QD._restore_general_control_map((;fields...,response=(;version=1)),nothing,"test";version=1)
    root = mktempdir()
    for map in (sampled,polynomial)
        restored = load(save(map;path=root))
        @test isequal(restored,map)
        @test hash(restored) == hash(map)
        @test map_values(restored,(.3,)) == map_values(map,(.3,))
        add_control_map!(device,map)
    end
    recipe = Recipe(device,[q])
    add_recipe!(device,:captured,recipe)
    loaded = load_device(save_device(joinpath(root,"device"),device))
    @test QD.recipe_equivalent(loaded.recipes[:captured],recipe)
    for map in (sampled,polynomial)
        @test loaded.control_maps[map.name] == map
        @test hash(loaded.control_maps[map.name]) == hash(map)
    end
    context = QD.BundleWriter(;code_sources=Dict())
    first = QD.intern_recipe!(context.writer,device.recipes[:captured],"first")
    second = QD.intern_recipe!(context.writer,loaded.recipes[:captured],"second")
    @test first["id"] == second["id"]
    @test isempty(context.nodes)
end
