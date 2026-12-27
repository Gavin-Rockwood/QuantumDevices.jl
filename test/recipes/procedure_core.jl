import SymbolicQuantumTheory as ProcedureSQT

const exchange_core_procedure = ProcedureSQT.@procedure (left,right) begin
    @step expand
    @step set_zero (left.a*right.a) (left.a'*right.a') exact=true
end
const passive_core_procedure = ProcedureSQT.@procedure (left,) begin
    @step set_zero left.missing_member exact=true
end
const parameterize_core_procedure = ProcedureSQT.@procedure (mode,) begin
    @step parameterize first_name => mode.n
    @step parameterize second_name => mode.n
end

@testset "Recipe procedure capture and explicit algebra binding" begin
    QD = QuantumDevices
    left,right = make_resonator(:left;frequency=5.,dimension=2),make_resonator(:right;frequency=5.2,dimension=3)
    components = Dict(:left=>left,:right=>right)
    spec = QD.capture_procedure(exchange_core_procedure;systems=(:left,:right),
        assumptions=("weak near-resonant coupling",))
    @test spec.mode === :same_basis
    @test occursin("sqt-procedure",spec.yaml)
    restored = QD.restore_recipe_procedure(spec.yaml,spec.systems,spec.bindings,spec.assumptions,spec.mode)
    @test QD.procedure_key(restored) == QD.procedure_key(spec)
    @test hash(QD.procedure_key(restored)) == hash(QD.procedure_key(spec))
    @test_throws ArgumentError QD.capture_procedure(exchange_core_procedure)
    @test_throws ArgumentError QD.capture_procedure(exchange_core_procedure;systems=(:left,:left))
    @test_throws ArgumentError QD.capture_procedure(exchange_core_procedure;mode=:unknown)
    @test_throws ArgumentError QD.capture_procedure(exchange_core_procedure;bindings=(extra=1,))
    @test_throws ArgumentError QD.capture_procedure("not-a-file.yaml")
    systems = QD.procedure_systems(spec,components,(:left,:right))
    @test Tuple(keys(first(systems).operators)) == Tuple(sort!(Symbol.(collect(keys(left.operators)));by=string))
    @test_throws ArgumentError QD.procedure_systems(spec,components,(:left,))
    H = left.hamiltonian+right.hamiltonian+.04*(op(:left,:a)+op(:left,:a)')*(op(:right,:a)+op(:right,:a)')
    snapshot = deepcopy(H)
    result = QD.run_procedure(spec,H,systems;path=(:target,))
    @test H == snapshot
    @test result.input === H
    @test result.output.algebra === nothing
    @test result.expanded.algebra === nothing
    l,r = QT.destroy(2),QT.destroy(3)
    unit_l,unit_r = QT.qeye(2),QT.qeye(3)
    operators = Dict(OperatorRef(:left,:a)=>QT.tensor(l,unit_r),
        OperatorRef(:left,:n)=>QT.tensor(l'*l,unit_r),
        OperatorRef(:right,:a)=>QT.tensor(unit_l,r),OperatorRef(:right,:n)=>QT.tensor(unit_l,r'*r))
    values = merge(QD.component_parameter_values(left),QD.component_parameter_values(right))
    expected = 5*operators[OperatorRef(:left,:n)]+5.2*operators[OperatorRef(:right,:n)]+
        .04*(QT.tensor(l,r')+QT.tensor(l',r))
    @test evaluate(result.expanded,values,operators) ≈ expected
    # A second occurrence must receive fresh local algebra binding.
    second = QD.run_procedure(spec,result.expanded,QD.procedure_systems(spec,components,(:left,:right));path=(:parent,))
    @test evaluate(second.expanded,values,operators) ≈ expected
    @test second.history !== result.history
    record = QD.derivation_record(result,spec,systems)
    @test record.steps isa Tuple
    @test record.definitions isa Tuple
    @test record.systems[1].owner === :left
    replay = QD.replay_record(record,spec;path=(:target,))
    @test replay.matches && replay.environment_matches
    @test replay.first_difference === nothing
    empty!(result.history.steps)
    @test length(record.steps) == 2
    passive = QD.capture_procedure(passive_core_procedure;systems=(:left,))
    @test isequal(QD.procedure_key(QD.restore_recipe_procedure(passive.yaml,passive.systems,passive.bindings,(),:same_basis)),QD.procedure_key(passive))
    @test_throws ArgumentError QD.run_procedure(passive,left.hamiltonian,(first(systems),);path=(:bad_member,))
end

@testset "Recipe named coefficients and captured relation data" begin
    QD = QuantumDevices
    mode = make_resonator(:mode;frequency=4.,dimension=2)
    names = (first_name=Symbolics.variable(:first_derived),second_name=Symbolics.variable(:second_derived))
    spec = QD.capture_procedure(parameterize_core_procedure;systems=(:mode,),bindings=names)
    systems = QD.procedure_systems(spec,Dict(:mode=>mode),(:mode,))
    result = QD.run_procedure(spec,mode.hamiltonian,systems)
    @test QD.refs(result.output,:param) == Set([names.second_name])
    @test QD.refs(result.expanded,:param) == QD.refs(mode.hamiltonian,:param)
    @test isequal(result.history.definitions,[names.first_name=>mode.variables["ν"],names.second_name=>names.first_name])
    record = QD.derivation_record(result,spec,systems)
    @test record.stages == (1:1,2:2)
    @test QD.replay_record(record,spec).matches
    @test_throws ArgumentError QD.capture_procedure(parameterize_core_procedure;systems=(:mode,))
    @test_throws ArgumentError QD.capture_procedure(parameterize_core_procedure;systems=(:mode,),
        bindings=(first_name=identity,second_name=names.second_name))
    facts = ProcedureSQT.Relations(positive=(mode.variables["ν"],))
    declaration = Meta.parse("@procedure begin\n @step simplify facts\nend")
    data = Dict(:facts=>facts)
    related = QD.capture_procedure(declaration;bindings=data,assumptions=(first(facts.assumptions),))
    data[:facts] = ProcedureSQT.Relations()
    @test related.bindings.facts == facts
    @test QD.run_procedure(related,mode.hamiltonian,()).expanded == mode.hamiltonian
    @test isequal(QD.procedure_key(QD.capture_procedure(related.yaml;bindings=related.bindings,assumptions=related.assumptions)),QD.procedure_key(related))
end

@testset "Procedure external selectors and data snapshots" begin
    QD = QuantumDevices
    component = make_resonator(:mode;frequency=3.,dimension=2)
    declaration = Meta.parse("@procedure (mode,) begin\n @step set_zero selector exact=true\nend")
    spec = QD.capture_procedure(declaration;systems=(:mode,),bindings=(selector=op(:mode,:n),))
    systems = QD.procedure_systems(spec,Dict(:mode=>component),(:mode,))
    result = QD.run_procedure(spec,component.hamiltonian,systems)
    @test isempty(QD.terms(result.expanded))
    @test QD.expression_owners(result.expanded) == Set([:mode])
    @test QD.replay_record(QD.derivation_record(result,spec,systems),spec).matches
    @test_throws ArgumentError QD.capture_procedure(declaration;bindings=(selector=op(:mode,:n),))
    substitution = Meta.parse("@procedure begin\n @step substitute replacements\nend")
    p,q = Symbolics.variable(:source_one),Symbolics.variable(:source_two)
    data = Dict(p=>2.,q=>3.)
    captured = QD.capture_procedure(substitution;bindings=(replacements=data,))
    data[p] = 9.
    @test captured.bindings.replacements[p] == 2.
    equal = QD.capture_procedure(substitution;bindings=(replacements=Dict(q=>3.,p=>2.),))
    @test isequal(QD.procedure_key(captured),QD.procedure_key(equal))
    @test hash(QD.procedure_key(captured)) == hash(QD.procedure_key(equal))
    @test QD.procedure_value_key((1,2)) != QD.procedure_value_key([1,2])
    @test_throws ArgumentError QD.capture_procedure(substitution;bindings=(replacements=identity,))
    @test_throws ArgumentError QD.capture_procedure(substitution;bindings=(replacements=Dict(),),
        assumptions=(ProcedureSQT.Assumption(0,ProcedureSQT.Nonzero()),))
    @test_throws ArgumentError QD.capture_procedure(substitution;bindings=(replacements=Dict(),),
        assumptions=(ProcedureSQT.Assumption(-1,ProcedureSQT.Nonnegative()),))
    @test_throws ArgumentError QD.capture_procedure(substitution;bindings=(replacements=Dict(),),
        assumptions=(ProcedureSQT.Property(identity),))
end

@testset "Procedure representation mode and replay diagnostics" begin
    QD = QuantumDevices
    component = make_resonator(:mode;frequency=3.,dimension=2)
    declaration = Meta.parse("@procedure replace_mode begin\n @step substitute source => replacement\nend")
    bindings = (source=op(:mode,:n),replacement=op(:new_mode,:n))
    physical = QD.capture_procedure(declaration;bindings)
    error = try
        QD.run_procedure(physical,component.hamiltonian,();path=(:nested,:target))
        nothing
    catch error
        error
    end
    @test error isa ArgumentError
    @test occursin("replace_mode",sprint(showerror,error))
    @test occursin("nested",sprint(showerror,error))
    @test occursin("mode=:analysis",sprint(showerror,error))
    analysis = QD.capture_procedure(declaration;bindings,mode=:analysis)
    result = QD.run_procedure(analysis,component.hamiltonian,())
    @test QD.expression_owners(result.expanded) == Set([:new_mode])
    record = QD.derivation_record(result,analysis,())
    @test QD.replay_record(record,analysis).matches
    changed = merge(record,(expanded=record.expanded+op(:new_mode,:n),))
    comparison = QD.replay_record(changed,analysis)
    @test !comparison.matches
    @test comparison.first_difference === :expanded
    drifted = merge(record,(environment=merge(record.environment,(julia="different",)),))
    comparison = QD.replay_record(drifted,analysis)
    @test comparison.matches && !comparison.environment_matches
end

@testset "Raw procedure owner inference preserves input order" begin
    QD = QuantumDevices
    owners = (:z,:a)
    captured = QD.capture_procedure_for_owners(exchange_core_procedure,owners)
    @test captured isa NamedTuple
    @test keys(captured) == (:yaml,:systems,:bindings,:assumptions,:mode)
    @test captured.systems === owners
    explicit = QD.capture_procedure_for_owners(exchange_core_procedure,owners;systems=(:a,:z))
    @test explicit.systems == (:a,:z)
    @test_throws ArgumentError QD.capture_procedure_for_owners(exchange_core_procedure,(:only,))
    no_inputs = Meta.parse("@procedure begin\n @step expand\nend")
    scalar = QD.capture_procedure_for_owners(no_inputs,owners)
    @test scalar.systems === ()
    @test_throws ArgumentError QD.capture_procedure_for_owners(parameterize_core_procedure,(:mode,))
    restored = QD.restore_recipe_procedure(captured)
    @test isequal(QD.procedure_key(restored),QD.procedure_key(captured))
    recaptured = QD.capture_procedure_for_owners(captured,owners)
    @test isequal(QD.procedure_key(recaptured),QD.procedure_key(captured))
    @test !QD.is_procedure_data((yaml="ordinary metadata",))
    @test_throws ArgumentError QD.restore_recipe_procedure((yaml="ordinary metadata",))
    @test_throws ArgumentError QD.capture_procedure_for_owners(merge(captured,(mode=:invalid,)),owners)
end

const raw_analysis_core_procedure = ProcedureSQT.@procedure (mode,) begin
    @step substitute mode.n => replacement
end

@testset "Raw procedure public analysis path" begin
    QD = QuantumDevices
    device = QuantumDevice(:raw_analysis)
    component = make_resonator(:mode;frequency=3.,dimension=2)
    calls = Ref(0)
    for (name,generator) in collect(component.operator_generators)
        component.operator_generators[name] = dimension -> (calls[] += 1; generator(dimension))
    end
    add_component!(device,component)
    recipe = Recipe(device,[component],raw_analysis_core_procedure;
        bindings=(replacement=op(:new_mode,:n),),mode=:analysis)
    @test recipe.procedure isa NamedTuple
    @test recipe.procedure.systems == (:mode,)
    result = QD.derive(device,recipe)
    @test QD.expression_owners(result.expanded) == Set([:new_mode])
    @test calls[] == 0
    @test_throws ArgumentError build(device,recipe)
    @test calls[] == 0
end
