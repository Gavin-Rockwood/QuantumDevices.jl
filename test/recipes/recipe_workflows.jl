import SymbolicQuantumTheory as WorkflowSQT

# A sign change makes the order of approximation and low-energy selection
# observable in a four-state test without any expensive physical construction.
const workflow_approximation = WorkflowSQT.@procedure (mode,) begin
    @step substitute mode.n => -mode.n
end

@model_recipe workflow_low_levels(q) begin
    approximation = workflow_approximation
    @step symbolic approximation dressing=false
    @step retain 0:2 dressing=false
end

@model_recipe workflow_numerical_first(q) begin
    @step retain 0:2 dressing=false
    @step symbolic workflow_approximation dressing=false
end

@model_recipe workflow_consecutive(q) begin
    @step symbolic workflow_approximation dressing=false
    @step symbolic workflow_approximation dressing=false
    @step retain 0:2 dressing=false
end

function workflow_replay_paths(captured, path=())
    paths = Tuple[]
    isnothing(captured.derivation) || push!(paths,path)
    for (alias,child) in captured.inputs
        append!(paths,workflow_replay_paths(child,(path...,alias)))
    end
    return paths
end

@testset "Reusable symbolic-first and numerical-first recipe factories" begin
    QD = QuantumDevices
    d = QuantumDevice(:recipe_factory_order)
    q = add_component!(d,make_resonator(:mode;frequency=1.1,dimension=4))
    symbolic = workflow_low_levels(d,q)
    numerical = workflow_numerical_first(d,q)
    consecutive = workflow_consecutive(d,q)
    @test !QD.symbolic_continuation(symbolic)
    @test QD.symbolic_continuation(symbolic.inputs.upstream.recipe)
    @test QD.symbolic_continuation(numerical)
    @test !QD.symbolic_continuation(numerical.inputs.upstream.recipe)
    @test numerical.inputs.upstream.recipe.states[:mode] == [0,1,2]
    inspected = derive(d,symbolic)
    @test inspected.history === nothing
    @test only(inspected.inputs).second.history !== nothing
    plan = graph(d,symbolic)
    @test plan.root.kind === :combine
    @test plan.root.dimension == 3
    symbolic_node = only(plan.root.edges).child
    @test symbolic_node.kind === :derive
    @test any(contains("defer intermediate eigensolves"),symbolic_node.details)
    leaf = only(symbolic_node.edges).child
    @test leaf.kind === :leaf
    @test any(contains("construction coordinates; no eigensolve"),leaf.details)
    @test !any(contains("diagonalize component"),leaf.details)
    explicit_plan = graph(d,numerical)
    @test any(contains("selected inputs"),only(explicit_plan.root.edges).child.details)
    symbolic_model = build(d,symbolic)
    numerical_model = build(d,numerical)
    consecutive_model = build(d,consecutive)
    @test symbolic_model.spectrum ≈ [-3.3,-2.2,-1.1]
    @test numerical_model.spectrum ≈ [-2.2,-1.1,0.]
    @test consecutive_model.spectrum ≈ [0.,1.1,2.2]
    @test diag(symbolic_model.operators[OperatorRef(:mode,:n)].data) ≈ [3.,2.,1.]
    @test diag(numerical_model.operators[OperatorRef(:mode,:n)].data) ≈ [0.,1.,2.]
    for model in (symbolic_model,numerical_model,consecutive_model)
        for path in workflow_replay_paths(model.recipe)
            @test replay_derivation(model;path).matches
        end
    end
    last_symbolic = only(consecutive_model.recipe.inputs).second
    first_symbolic = only(last_symbolic.inputs).second
    @test last_symbolic.operators === first_symbolic.operators
    @test last_symbolic.operator_products === first_symbolic.operator_products
end

@testset "Composing reusable three-level branches with gates and portable replay" begin
    QD = QuantumDevices
    d = QuantumDevice(:recipe_factory_pair)
    left = add_component!(d,make_resonator(:branch_z;frequency=1.1,dimension=4))
    right = add_component!(d,make_resonator(:branch_a;frequency=1.7,dimension=4))
    left_recipe,right_recipe = workflow_low_levels(d,left),workflow_low_levels(d,right)
    a,b = left.operators["a"],right.operators["a"]
    coupling = Interaction(:coupling,.03*(a+a')*(b+b'))
    combined = Recipe(d,(left=left_recipe,right=right_recipe);interactions=[coupling],dressing=false)
    @test !QD.symbolic_continuation(combined)
    @test keys(combined.inputs) == (:left,:right)
    inspected = derive(d,combined)
    @test first.(inspected.inputs) == [:left,:right]
    @test inspected.history === nothing
    graph_view = graph(d,combined)
    @test graph_view.root.kind === :combine
    @test graph_view.root.dimension == 9
    @test [edge.name for edge in graph_view.root.edges] == [:left,:right]
    model = build(d,combined)
    number = Diagonal([3.,2.,1.])
    ladder = [0. 0. 0.;sqrt(3) 0. 0.;0. sqrt(2) 0.]
    unit = Matrix{Float64}(I,3,3)
    expected = -1.1kron(number,unit)-1.7kron(unit,number)+.03kron(ladder+ladder',ladder+ladder')
    @test Matrix(model.H.data) ≈ expected
    @test get_hamiltonian(model.recipe) == inspected.expanded
    paths = workflow_replay_paths(model.recipe)
    @test length(paths) == 2
    for path in paths
        @test replay_derivation(model;path).matches
    end
    saved = add_recipe!(d,:coupled,combined)
    @test QD.recipe_equivalent(saved,draft(saved))
    pulse = Pulse(Constant(;duration=1.);amplitude=.02)
    gate_recipe = GateRecipe(saved;controls=[Control(:frequency,left.variables["ν"],pulse;relative=true)])
    reused = make_hamiltonian(model,gate_recipe)
    @test reused(nothing,.5) ≈ model.H-.02*model.operators[OperatorRef(:branch_z,:n)]
    gate = QuantumGate(:drive,gate_recipe)
    attach_artifact!(gate,:model,model)
    add_gate!(d,gate)
    mktempdir() do directory
        standalone = save(saved;path=directory)
        restored_recipe = load(standalone)
        @test QD.recipe_equivalent(saved,restored_recipe)
        @test derive(d,restored_recipe).expanded == inspected.expanded
        folder = save_device(joinpath(directory,"device"),d)
        restored_device = load_device(folder)
        restored_gate = get_gate(restored_device,:drive)
        restored_model = restored_gate.artifacts[:model]
        @test restored_model.H ≈ model.H
        @test restored_model.operators === restored_model.recipe.operators
        @test workflow_replay_paths(restored_model.recipe) == paths
        for path in paths
            @test replay_derivation(restored_model;path).matches
        end
        rebuilt_callback = make_hamiltonian(restored_model,restored_gate.recipe;device=restored_device)
        @test rebuilt_callback(nothing,.5) ≈ reused(nothing,.5)
        @test derive(restored_device,:coupled).expanded == inspected.expanded
    end
end

@testset "Deferred symbolic graph keeps analysis restrictions visible" begin
    QD = QuantumDevices
    d = QuantumDevice(:analysis_chain_graph)
    q = add_component!(d,make_resonator(:mode;dimension=4))
    analysis = Recipe(d,[q],workflow_approximation;mode=:analysis,dressing=false)
    final = Recipe(analysis,workflow_approximation;dressing=false)
    view = graph(d,final)
    intermediate = only(view.root.edges).child
    @test intermediate.kind === :derive
    @test any(contains("analysis-only"),intermediate.details)
    @test any(contains("Procedure systems: mode"),intermediate.details)
    @test !any(contains("recompute eigensystem"),intermediate.details)
    @test any(contains("construction coordinates; no eigensolve"),only(intermediate.edges).child.details)
    @test_throws ArgumentError build(d,final)
end
