import SymbolicQuantumTheory as ProcedureIOSQT
const passive_io_procedure = ProcedureIOSQT.@procedure (mode,) begin
    @step set_zero mode.missing_member exact=true
end
const selected_io_procedure = Meta.parse("@procedure begin\n @step set_zero selected exact=true\nend")
const related_io_procedure = Meta.parse("@procedure begin\n @step simplify relations=facts\nend")

@testset "Passive procedure persistence and recipe identity" begin
    QD = QuantumDevices
    d = QuantumDevice(:passive_procedures)
    component = add_component!(d,make_resonator(:mode;dimension=2))
    spec = QD.capture_procedure(passive_io_procedure;systems=(:mode,),mode=:analysis,
        assumptions=("inspection only",))
    recipe = Recipe(d,[component];procedure=spec)
    saved = add_recipe!(d,:passive,recipe)
    @test saved.procedure == spec
    @test draft(saved).procedure == spec
    @test QD.recipe_stage_operation(saved,[saved.inputs.mode.recipe]) === :derive
    display = repr(MIME"text/plain"(),graph(d,saved))
    @test occursin("[derive]",display)
    @test occursin("analysis-only",display)
    @test occursin("procedure=analysis",sprint(show,saved))
    @test QD.recipe_equivalent(saved,draft(saved))
    @test !QD.recipe_equivalent(saved,Recipe(d,[component]))
    inherited = Recipe(d,Leaf(component=:mode,dimension=2);procedure=spec)
    @test inherited.procedure == spec
    @test inherited.inputs.upstream.recipe isa Leaf
    # Accessing missing_member would throw if save/load/inspection ran it.
    mktempdir() do directory
        folder = save_device(joinpath(directory,"device"),d)
        restored = load_device(folder)
        @test restored.recipes[:passive].procedure == spec
        @test QD.recipe_equivalent(restored.recipes[:passive],saved)
        object_folder = save(saved;path=directory)
        object = load(object_folder)
        @test QD.recipe_equivalent(object,saved)
        @test_throws ArgumentError derive(restored,restored.recipes[:passive])
    end
    base = Recipe(d,[component])
    bound_spec = QD.capture_procedure(selected_io_procedure;
        bindings=(selected=base.inputs.mode.operators.a,))
    bound = QD.CompositeRecipe(base.components,base.inputs,base.states,base.overrides,
        base.interactions,base.max_dimension,base.scope,base.dressing,base.dressing_options,
        base.control_maps,base.name,bound_spec)
    copied = draft(bound)
    @test copied.scope != bound.scope
    @test only(QD.refs(copied.procedure.bindings.selected,:op)).scope == copied.scope
    @test QD.recipe_equivalent(bound,copied)
    writer = QD.RecordWriter()
    first = QD.intern_recipe!(writer,bound,"first")
    second = QD.intern_recipe!(writer,copied,"second")
    @test first["id"] == second["id"]
    reader = QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
    restored = QD._decode_record(first,reader,"bound")
    @test only(QD.refs(restored.procedure.bindings.selected,:op)).scope == restored.scope
    @test QD.recipe_equivalent(bound,restored)
    @test_throws ArgumentError Recipe(d,[component];procedure=bound_spec)
    legacy = load_device(joinpath(@__DIR__,"../fixtures/schema6/quadratures"))
    @test isnothing(legacy.recipes[:quadratures].procedure)
end

@testset "Portable procedure relations and invalid records" begin
    QD = QuantumDevices
    frequency = Symbolics.variable(:procedure_io_frequency)
    facts = ProcedureIOSQT.Relations(positive=(frequency,))
    property = ProcedureIOSQT.Property(:regime,:weak)
    assumption = ProcedureIOSQT.Assumption(frequency,ProcedureIOSQT.Property(:real))
    equation = ProcedureIOSQT.Equation(frequency,frequency)
    rule = ProcedureIOSQT.RewriteRule(frequency,frequency;premises=(assumption,))
    spec = QD.capture_procedure(related_io_procedure;bindings=(;facts),assumptions=(property,assumption,equation,rule,facts))
    writer = QD.RecordWriter()
    encoded = QD._procedure_record(spec,writer,"procedure")
    reader() = QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
    restored = QD._decode_record(encoded,reader(),"procedure")
    @test restored == spec
    @test hash(restored) == hash(spec)
    @test restored.bindings.facts == facts
    @test restored.assumptions == spec.assumptions
    for invalid in (merge(encoded,Dict("version"=>2)),merge(encoded,Dict("mode"=>"unknown")),
                    merge(encoded,Dict("systems"=>["mode","mode"])),merge(encoded,Dict("declaration"=>"not a procedure")))
        @test_throws ArgumentError QD._decode_record(invalid,reader(),"invalid")
    end
    bad_bindings = deepcopy(encoded)
    bad_bindings["bindings"] = QD._encode_record((;extra=1),writer,"extra")
    @test_throws ArgumentError QD._decode_record(bad_bindings,reader(),"invalid/bindings")
    bad_relation = QD._encode_record(assumption,writer,"relation")
    bad_relation["kind"] = "ExecutableFactory"
    @test_throws ArgumentError QD._decode_record(bad_relation,reader(),"invalid/relation")
end

@testset "Passive derivation provenance validation" begin
    QD = QuantumDevices
    d = QuantumDevice(:stored_derivation)
    component = add_component!(d,make_resonator(:mode;dimension=2))
    passive = QD.capture_procedure(passive_io_procedure;systems=(:mode,),mode=:analysis)
    recipe = Recipe(d,[component];procedure=passive)
    shorthand = Symbolics.variable(:stored_shorthand)
    system = (;owner=:mode,members=(:a=>op(:mode,:a),:n=>op(:mode,:n)))
    captured = (;input=component.hamiltonian,output=component.hamiltonian,expanded=component.hamiltonian,
        definitions=(shorthand=>component.variables["ν"],),stages=(1:1,),steps=(),systems=(system,),assumptions=(),
        environment=QD.procedure_environment())
    resolved = ResolvedRecipe(recipe,Dict{Symbolics.Num,Number}(),Pair{Symbol,ResolvedRecipe}[];derivation=captured)
    writer = QD.RecordWriter()
    reader() = QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
    encoded = QD._encode_record(resolved,writer,"resolved")
    restored = QD._decode_record(encoded,reader(),"resolved")
    @test restored.derivation == resolved.derivation
    @test restored.derivation.stages === captured.stages
    for replacement in (nothing,merge(captured,(;expanded=1)),merge(captured,(;systems=())),
                        merge(captured,(;systems=((;owner=:other,members=system.members),))),
                        merge(captured,(;systems=((;owner=:mode,members=(:wrong=>op(:mode,:a),)),))),
                        merge(captured,(;stages=(2:2,))))
        tampered = deepcopy(encoded)
        tampered["fields"]["derivation"] = QD._encode_record(replacement,writer,"tampered")
        @test_throws ArgumentError QD._decode_record(tampered,reader(),"tampered")
    end
    missing_field = deepcopy(encoded)
    delete!(missing_field["fields"],"derivation")
    @test_throws ArgumentError QD._decode_record(missing_field,reader(),"missing")
    plain = ResolvedRecipe(Recipe(d,[component]),Dict{Symbolics.Num,Number}(),Pair{Symbol,ResolvedRecipe}[])
    old = QD._encode_record(plain,writer,"old")
    delete!(old["fields"],"derivation")
    @test isnothing(QD._decode_record(old,reader(),"old").derivation)
end

const assignment_io_procedure = ProcedureIOSQT.@procedure (mode,) begin
    @step expand
end

@testset "Built recipes own portable assignments once" begin
    QD = QuantumDevices
    d = QuantumDevice(:recipe_assignments)
    component = add_component!(d,make_resonator(:mode;frequency=2.,dimension=2))
    initial = Recipe(d,[component];dressing=false)
    definition = Recipe(initial,assignment_io_procedure;dressing=false)
    model = build(d,definition)
    @test model.operators === model.recipe.operators
    @test model.operator_products === model.recipe.operator_products
    @test get_hamiltonian(model.recipe) === model.hamiltonian
    @test !isnothing(only(model.recipe.inputs).second.hamiltonian)
    writer = QD.RecordWriter()
    reader() = QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
    encoded = QD._encode_record(model,writer,"model")
    @test Set(keys(encoded["fields"])) == Set(("recipe","H","eigensystem","owners"))
    restored = QD._decode_record(encoded,reader(),"model")
    @test restored.H == model.H
    @test restored.operators === restored.recipe.operators
    @test restored.operator_products === restored.recipe.operator_products
    @test restored.hamiltonian == model.hamiltonian
    @test get_hamiltonian(only(restored.recipe.inputs).second) == get_hamiltonian(only(model.recipe.inputs).second)
    @test replay_derivation(restored).matches
    gate = QuantumGate(:cache,GateRecipe(definition;duration=1.))
    attach_artifact!(gate,:model,model)
    add_gate!(d,gate)
    mktempdir() do directory
        folder = save_device(joinpath(directory,"saved"),d)
        again = get_gate(load_device(folder),:cache).artifacts[:model]
        @test again.operators === again.recipe.operators
        @test again.operator_products === again.recipe.operator_products
        @test again.H == model.H
        @test replay_derivation(again).matches
    end
    missing = deepcopy(encoded)
    delete!(missing["fields"]["recipe"]["fields"],"operator_products")
    @test_throws ArgumentError QD._decode_record(missing,reader(),"partial")
    missing_word = deepcopy(encoded)
    missing_word["fields"]["recipe"]["fields"]["operator_products"] = QD._encode_record(Dict(),writer,"missing_word")
    @test_throws ArgumentError QD._decode_record(missing_word,reader(),"missing_word")
    # Historical models stored these assignments on NumericalModel instead.
    legacy = deepcopy(encoded)
    for (name,value) in (("hamiltonian",model.hamiltonian),("operators",model.operators),("operator_products",model.operator_products))
        legacy["fields"][name] = QD._encode_record(value,writer,"legacy/$name")
    end
    function drop_assignments!(record)
        if record isa AbstractDict
            if get(record,"kind",nothing) == "ResolvedRecipe" && haskey(record,"fields")
                foreach(name -> delete!(record["fields"],name),("hamiltonian","operators","operator_products"))
            end
            foreach(drop_assignments!,values(record))
        elseif record isa AbstractVector
            foreach(drop_assignments!,record)
        end
        return record
    end
    drop_assignments!(legacy["fields"]["recipe"])
    old = QD._decode_record(legacy,reader(),"legacy")
    @test old.H == model.H
    @test old.hamiltonian == model.hamiltonian
    @test old.operators === old.recipe.operators
    @test isnothing(only(old.recipe.inputs).second.hamiltonian)
    @test_throws ArgumentError get_hamiltonian(only(old.recipe.inputs).second)
    absent = deepcopy(encoded)
    drop_assignments!(absent["fields"]["recipe"])
    @test_throws ArgumentError QD._decode_record(absent,reader(),"absent")
    conflicting = deepcopy(encoded)
    for name in ("hamiltonian","operators","operator_products")
        conflicting["fields"][name] = legacy["fields"][name]
    end
    @test QD._decode_record(conflicting,reader(),"consistent").H == model.H
    conflicting["fields"]["hamiltonian"] = QD._encode_record(val(0),writer,"conflicting")
    @test_throws ArgumentError QD._decode_record(conflicting,reader(),"conflicting")
end
