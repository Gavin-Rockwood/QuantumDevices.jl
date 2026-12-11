@testset "captured recipe and model input views" begin
    d=QuantumDevice(:captured_views)
    q=add_component!(d,make_qubit(:q;frequency=5.))
    ν=q.variables["ν"]
    recipe=Recipe(d,[q])
    @test recipe.variables[string(ν)] === ν
    @test Set(values(recipe.variables))==Set(keys(recipe.parameters))
    @test recipe.parameters[string(ν)]==5.
    @test recipe.parameters isa AbstractDict{Symbolics.Num,Number}
    q.parameters["ν"]=6.
    @test recipe.parameters[string(ν)]==5.
    model=build(d,recipe)
    @test model.parameters[ν]==5.
    @test model.recipe.parameters[ν]==5.
    @test isequal(model.variables,model.recipe.variables)
    @test isequal(model.variables,recipe.variables)
    @test model.parameters==model.recipe.parameters
    @test model.parameters[string(ν)]==5.
    symbolic_hamiltonian=make_hamiltonian(model,[ν];auto_time_dependence=false)
    named_hamiltonian=make_hamiltonian(model,[string(ν)];auto_time_dependence=false)
    runtime=Dict(ν=>5.25)
    @test named_hamiltonian(Dict(string(ν)=>5.25),0.).data ≈ symbolic_hamiltonian(runtime,0.).data
    @test_throws KeyError named_hamiltonian(runtime,0.)
    @test_throws ArgumentError make_hamiltonian(model,[ν,string(ν)])
    @test_throws ArgumentError make_hamiltonian(model,[string(ν),ν])
    @test_throws ArgumentError make_hamiltonian(model,[ν,ν])
    dynamic_named=make_hamiltonian(model,[string(ν)])
    dynamic_symbolic=make_hamiltonian(model,[ν])
    @test dynamic_named(Dict(string(ν)=>(t->5.25+t)),.2) ≈ dynamic_symbolic(Dict(ν=>(t->5.25+t)),.2)
    @test_throws ArgumentError make_hamiltonian(model,["unknown_input"])
    @test_throws ArgumentError make_hamiltonian(model,string(ν))
    @test build(d,recipe;parameters=Dict(ν=>7.)).parameters[string(ν)]==7.
    recipe.overrides[ν]=5.5
    @test recipe.parameters[string(ν)]==5.5
    @test model.parameters[ν]==5.
    @test model.parameters === model.recipe.parameters
    @test !hasproperty(model, :resolved_parameters)
    @test !hasproperty(model.recipe, :resolved_parameters)
    @test_throws ErrorException model.resolved_parameters
    @test_throws ErrorException model.recipe.resolved_parameters
    @test model.parameters[ν] == model.parameters[Symbol(string(ν))] == 5.
    @test QuantumDevices.scalar_parameter_values(model.parameters) === getfield(model.parameters, :_values)
    operators=Dict(OperatorRef(:q,:z)=>QT.sigmaz())
    @test evaluate(model.hamiltonian,model.parameters,operators) ≈ evaluate(model.hamiltonian,Dict(model.parameters),operators)
    @test length(model.parameters) == 1
    @test repr(model.parameters) == repr(Dict{Symbolics.Num,Number}(ν=>5.))
    symbolic_name=make_hamiltonian(model,[Symbol(string(ν))];auto_time_dependence=false)
    @test symbolic_name(Dict(Symbol(string(ν))=>5.25),0.) ≈ symbolic_hamiltonian(runtime,0.)
    @test haskey(model.parameters, ν) && haskey(model.parameters, string(ν))
    @test get(model.parameters, "absent", nothing) === nothing
    @test_throws MethodError setindex!(model.parameters, 100., ν)
    @test_throws MethodError setindex!(recipe.parameters, 100., string(ν))
    detached=copy(recipe.parameters)
    detached[ν]=100.;empty!(detached)
    backing=model.parameters._values
    backing[ν]=100.
    @test model.parameters[ν]==5.
    @test recipe.parameters[string(ν)]==5.5
    saved=add_recipe!(d,:saved,recipe)
    @test_throws MethodError setindex!(d.recipes[:saved].overrides,8.,ν)
    editable=draft(d.recipes[:saved])
    editable.overrides[ν]=8.
    @test editable.parameters[string(ν)]==8.
    @test d.recipes[:saved].parameters[string(ν)]==5.5
    unbound=Leaf(component=:q)
    @test_throws ArgumentError unbound.variables
    @test_throws ArgumentError unbound.parameters
    @test build(d,unbound).parameters[ν]==6.
    # A known empty declaration set is distinct from an unbound leaf.
    empty_leaf=Leaf(component=:empty,input_defaults=QuantumDevices.RecipeMap(Dict{Symbolics.Num,Number}()))
    @test isempty(empty_leaf.variables)
    @test isempty(empty_leaf.parameters)
    g=Symbolics.variable(:mixed_runtime_g)
    unresolved=Recipe(d,[q];interactions=[Interaction(:shift,g*q.operators["z"])])
    @test ismissing(unresolved.parameters[string(g)])
    @test Set(keys(unresolved.parameters))==Set(values(unresolved.variables))
    coupled=build(d,Recipe(d,[q];interactions=[Interaction(:shift,g*q.operators["z"])],parameters=Dict(g=>.1)))
    @test coupled.parameters[string(g)]==.1
    mixed_static=make_hamiltonian(coupled,[string(ν),g];auto_time_dependence=false)
    symbols_static=make_hamiltonian(coupled,[ν,g];auto_time_dependence=false)
    @test mixed_static(Dict{Any,Any}(string(ν)=>6.2,g=>.3),.2) ≈ symbols_static(Dict(ν=>6.2,g=>.3),.2)
    mixed_dynamic=make_hamiltonian(coupled,[string(ν),g])
    symbols_dynamic=make_hamiltonian(coupled,[ν,g])
    @test mixed_dynamic(Dict{Any,Any}(string(ν)=>(t->6.0 + t),g=>(t->.1+t)),.2) ≈
        symbols_dynamic(Dict(ν=>(t->6.0 + t),g=>(t->.1+t)),.2)
    @test_throws ArgumentError make_hamiltonian(coupled,[g,string(g)])
    captured=QuantumDevices.RecipeMap(Dict(ν=>5.))
    conflicting=Combine(inputs=[
        Input(:left,Leaf(component=:left,parameters=Dict(ν=>1.),input_defaults=captured),[0]),
        Input(:right,Leaf(component=:right,parameters=Dict(ν=>2.),input_defaults=captured),[0]),
    ])
    @test_throws ArgumentError conflicting.parameters
    q.variables["ν"]=Symbolics.variable(:changed_input)
    @test_throws ArgumentError build(d,recipe)
end

@testset "parameter identity storage and name ambiguity" begin
    first = Symbolics.variable(:same_input; T=Real)
    second = Symbolics.variable(:same_input; T=Float64)
    @test string(first) == string(second)
    @test !isequal(first, second)
    source = Dict(first=>1., second=>2.)
    parameters = QuantumDevices.ParameterValues(source)
    source[first] = 9.
    @test length(parameters) == 2
    @test Set(keys(parameters)) == Set([first, second])
    @test parameters[first] == 1.
    @test parameters[second] == 2.
    @test_throws ArgumentError parameters["same_input"]
    @test_throws ArgumentError parameters[:same_input]
    @test_throws ArgumentError haskey(parameters, "same_input")
    @test_throws ArgumentError get(parameters, "same_input", 0.)
    @test typeof(parameters) == typeof(QuantumDevices.ParameterValues(Dict(first=>1.)))
    empty!(parameters._names)
    empty!(parameters._ambiguous)
    @test_throws ArgumentError parameters["same_input"]
    @test QuantumDevices.parameter_identity(parameters, first) === first
    @test QuantumDevices.parameter_identity(parameters, second) === second
    @test merge(parameters, Dict(first=>3.))[first] == 3.
    unresolved = QuantumDevices.ParameterValues(Dict(first=>missing))
    @test ismissing(unresolved[first])
    @test ismissing(unresolved["same_input"])
end
