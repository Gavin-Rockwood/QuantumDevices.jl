@testset "Portable values, pulses and scope ownership" begin
    QD=QuantumDevices
    function roundtrip(value)
        w=QD.RecordWriter();record=QD._encode_record(value,w,"test")
        reader=QD.RecordReader(w.recipes,w.arrays,Dict(),Set(),Dict(),Dict())
        return QD._decode_record(record,reader,"test")
    end
    for value in (nothing,missing,true,false,:key,"value",Int8(-3),UInt128(100),Float16(.5),Float32(-0.),2//3,1+2im,(1,:a),Dict(:x=>1),Set([:x,:y]))
        @test isequal(roundtrip(value),value)
    end
    bigvalue=setprecision(BigFloat,300) do;BigFloat(1)/7;end
    @test isequal(roundtrip(bigvalue),bigvalue)
    @test precision(roundtrip(bigvalue))==300
    for value in (reshape(collect(1:6),2,3),ComplexF64[1+2im 3;4 5],Float32[],Bool[true,false])
        @test roundtrip(value)==value
        @test eltype(roundtrip(value))==eltype(value)
    end
    for object in (QT.basis(3,1),QT.basis(3,1)',QT.qeye(3),QT.tensor(QT.qeye(2),QT.qeye(3)),QT.QuantumObject(QD.sparsevec([1,3],ComplexF64[1,2],4)))
        restored=roundtrip(object)
        @test restored.data==object.data
        @test QD.issparse(restored.data)==QD.issparse(object.data)
        @test eltype(restored.data)==eltype(object.data)
        @test restored.dimensions==object.dimensions
        @test typeof(restored.type)==typeof(object.type)
    end
    for envelope in (Constant(;duration=1.),Gaussian(.1;duration=1.),GaussianZero(.1;duration=1.),SineSquared(;duration=1.),Cosine(;duration=1.),Blackman(;duration=1.),Sech(.1;duration=1.),Bump(.4;duration=1.),DRAG(.1;duration=1.),Slepian(2.;duration=1.,samples=7),GaussianSquare(.1;duration=1.),ErfSquare(.1;duration=1.),RampedFlattop(.1;duration=1.))
        pulse=Pulse(envelope;duration=1.,amplitude=.2,offset=.1,delay=.2)
        restored=roundtrip(pulse)
        @test restored.(range(0,1.3;length=11))≈pulse.(range(0,1.3;length=11))
        @test pulse_tstops(restored)==pulse_tstops(pulse)
    end
    for envelope in (Gaussian(;duration=4.,sigma=.5).falling,
        EnvelopeSequence((shape=Constant(;duration=1.),scale=im),(shape=Constant(;duration=2.),scale=-2)))
        restored=roundtrip(Pulse(envelope))
        @test restored.(0:.1:3)≈Pulse(envelope).(0:.1:3)
    end
    writer=QD.RecordWriter()
    fields=Dict("sigma"=>QD._encode_record(.4,writer,"legacy/sigma"),"center"=>QD._encode_record(.3,writer,"legacy/center"))
    reader=QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
    from_v1=QD._decode_record(Dict("tag"=>"pulse","id"=>"gaussian","fields"=>fields),reader,"legacy")
    @test from_v1(.2,2.)≈exp(-(.2-.3)^2/(2*.4^2))
    legacy=QD.LegacyEnvelope(:Gaussian,(;sigma=.4,center=.3),nothing)
    restored=roundtrip(Pulse(legacy;duration=2.))
    @test restored.(0:.1:3)≈Pulse(legacy;duration=2.).(0:.1:3)
    pulse=Pulse(InterpolatedEnvelope([0.,.5,1.],[0.,1.,0.];duration=1.),.1;duration=1.,amplitude=.2,offset=.1,phase=.2)
    @test roundtrip(pulse).(0:.1:1)≈pulse.(0:.1:1)
    sequence=PulseSequence(Pulse(Constant(;duration=.2);duration=.2),Pulse(RampedFlattop(.02;duration=.2);duration=.2);delay=.1,offset=.2)
    @test roundtrip(sequence).(0:.05:.6)≈sequence.(0:.05:.6)
    tracking=TrackingResult(((0,),),(1,),1,[QT.basis(2,0)],(;energies=[1.]),[1],(;overlaps=[1.]),[LabelDiagnostic(1.,0.,false,false)])
    view=roundtrip(tracking.other.energies)
    @test view isa TrackedData
    @test view((0,))==1.
    getfield(view.tracking,:_other).energies[1]=2.
    @test view[1]==2.
    # Scope normalization shares definition records but preserves each consuming owner.
    d=QuantumDevice(:scope);q=make_resonator(:q;dimension=2);add_component!(d,q)
    inner=Recipe(d,[q];initial_dims=Dict(q=>2),states=Dict(q=>0:1))
    outer=Recipe(inner;states=[(0,),(1,)],max_dimension=2)
    w=QD.RecordWriter();a=QD.intern_recipe!(w,outer,"a");b=QD.intern_recipe!(w,draft(outer),"b")
    @test a["id"]==b["id"]
    reader=QD.RecordReader(w.recipes,w.arrays,Dict(),Set(),Dict(),Dict())
    restored=QD.restore_recipe_reference(reader,a,"a")
    @test restored.inputs.upstream.scope==restored.scope
    # Definitions are restored without numerical builds; explicit build remains valid.
    @test build(d,restored).H.data≈build(d,outer).H.data
    compatible=Combine(inputs=[Input(:one,Leaf(component=:q,dimension=2),[0,1])])
    @test build(d,roundtrip(compatible)).H.data≈build(d,compatible).H.data
    @test_throws ArgumentError roundtrip((;unsupported=()->0))
end

@testset "baked diagnostic phases retain portable keyed ownership" begin
    QD = QuantumDevices
    function roundtrip_phases(value)
        writer = QD.RecordWriter()
        record = QD._encode_record(value, writer, "phases")
        reader = QD.RecordReader(writer.recipes, writer.arrays, Dict(), Set(), Dict(), Dict())
        return QD._decode_record(record, reader, "phases")
    end
    device = QuantumDevice(:portable_label_phases)
    q = add_component!(device, make_qubit(:q; frequency=4.))
    frequency = q.variables["ν"]
    recipe = Recipe(device, [q]; states=Dict(q=>0:1), free=(frequency,))
    baked = bake(device, recipe)
    reference = build(baked)
    shifted = build(baked; parameters=Dict(frequency=>4.01))
    legacy = build(device, recipe)
    for model in (reference, shifted, legacy)
        restored = roundtrip_phases(model)
        @test restored.H == model.H
        @test restored.labeling.keys == model.labeling.keys
        @test collect(restored.labeling.diagnostics) == collect(model.labeling.diagnostics)
        @test hasproperty(restored.labeling.accuracy, :phases) == hasproperty(model.labeling.accuracy, :phases)
        if hasproperty(model.labeling.accuracy, :phases)
            for key in model.labeling.keys
                @test restored.labeling.accuracy.phases(key) == model.labeling.accuracy.phases(key)
            end
            # TrackedData selectors continue to refer to the restored owner's array.
            view = roundtrip_phases(model.labeling.accuracy.phases)
            @test getfield(view, :_storage) === getfield(view.tracking, :_accuracy).phases
            @test collect(view) == collect(model.labeling.accuracy.phases)
        end
    end
    reference_snapshot = roundtrip_phases(QD._gate_reference(shifted))
    @test collect(reference_snapshot.tracking.accuracy.phases) == collect(shifted.labeling.accuracy.phases)
    mktempdir() do root
        bundle = QuantumDevice(:label_phase_bundle; metadata=(; model=shifted))
        folder = save(bundle; path=root)
        @test QD.YAML.load_file(joinpath(folder, "device.yaml"))["schema"] == 7
        restored = load_device(folder).metadata.model
        @test collect(restored.labeling.accuracy.phases) == collect(shifted.labeling.accuracy.phases)
        @test all(restored.labeling.diagnostics(key) == shifted.labeling.diagnostics(key) for key in shifted.labeling.keys)
    end
end

@testset "runtime recipe aliases retain portable named input records" begin
    QD = QuantumDevices
    d = QuantumDevice(:portable_runtime_aliases)
    q = add_component!(d, make_qubit(:q))
    base = Recipe(d, [q]; states = Dict(q => [0, 1]))
    recipe = QD.snapshot_recipe(d, Recipe(d, (named_alias = base,)))
    writer = QD.RecordWriter()
    reference = QD._encode_record(recipe, writer, "recipe")
    record = writer.recipes[reference["id"]]
    # This is the established portable representation, also emitted before the
    # runtime alias container was introduced. No schema migration is necessary.
    @test record["fields"]["inputs"]["tag"] == "named_tuple"
    @test record["fields"]["inputs"]["keys"] == ["named_alias"]
    reader = QD.RecordReader(writer.recipes, writer.arrays, Dict(), Set(), Dict(), Dict())
    @test_throws ArgumentError QD._restore_recipe_inputs(1, reader, "recipe/inputs")
    bad_inputs = deepcopy(record["fields"]["inputs"])
    push!(bad_inputs["keys"], "named_alias")
    push!(bad_inputs["values"], first(bad_inputs["values"]))
    @test_throws ArgumentError QD._restore_recipe_inputs(bad_inputs, reader, "recipe/inputs")
    restored = QD._decode_record(reference, reader, "recipe")
    @test restored.inputs isa QD.RecipeInputs
    @test keys(restored.inputs) == (:named_alias,)
    @test QD.recipe_equivalent(recipe, restored)
    @test QD.recipe_hash(recipe) == QD.recipe_hash(restored)
    @test QD.canonical_recipe_record(recipe, QD.RecordWriter(), "recipe") ==
        QD.canonical_recipe_record(restored, QD.RecordWriter(), "recipe")
    trial = draft(restored)
    trial.inputs.named_alias.recipe.states[:q][1] = 1
    @test restored.inputs.named_alias.recipe.states[:q][1] == 0
end

@testset "portable snapshot matrices retain read-only ownership" begin
    QD = QuantumDevices
    source = QD.RecipeMap(Dict(:matrix => reshape(collect(1:4), 2, 2)))
    writer = QD.RecordWriter()
    record = QD._encode_record(source, writer, "metadata")
    reader = QD.RecordReader(writer.recipes, writer.arrays, Dict(), Set(), Dict(), Dict())
    restored = QD._decode_record(record, reader, "metadata")
    @test restored[:matrix] isa QD.RecipeArray
    @test restored[:matrix] == source[:matrix]
    @test QD.recipe_value_stable(restored)
    @test_throws Exception (restored[:matrix][1] = 9)
    restored[:matrix].items[1] = 9
    @test restored[:matrix][1] == 1
    trial = QD.thaw_recipe_value(restored)
    trial[:matrix][1] = 9
    @test restored[:matrix][1] == 1
end
