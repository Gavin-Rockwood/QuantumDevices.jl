struct RuntimeExtensionEnvelope <: AbstractEnvelope
    level::Float64
end
QuantumDevices.envelope_value(e::RuntimeExtensionEnvelope,t,d)=e.level*(1-t/d)
QuantumDevices.envelope_tstops(e::RuntimeExtensionEnvelope,d)=(d/2,)

struct RuntimeGetindexOnly{D}
    values::D
end
Base.getindex(p::RuntimeGetindexOnly,key::String)=p.values[key]
_runtime_callback_allocations(f,p)=@allocated f(p,.2)

@testset "Canonical scalar runtime Hamiltonians" begin
    QD=QuantumDevices
    device=QuantumDevice(:scalar_runtime)
    q=add_component!(device,make_qubit(:q;frequency=.13))
    model_recipe=Recipe(device,[q])
    a,b=Symbolics.variable(:runtime_a),Symbolics.variable(:runtime_b)
    gate_recipe = draft(model_recipe)
    merge!(gate_recipe.overrides, Dict(a=>0.,b=>0.))
    term=Interaction(:nonlinear,a^2*b*gate_recipe.inputs.q.operators.x)
    first_pulse=Pulse(Gaussian(.2;duration=1.);amplitude=0.)
    second_pulse=Pulse(Constant(;duration=1.);amplitude=.3)
    gate=GateRecipe(gate_recipe;terms=[term],controls=[Control(:drive,a,first_pulse),Control(:bias,b,second_pulse)])
    prepared=build(device,gate)
    paths=("drive/amplitude","drive/duration","bias/amplitude")
    H=make_hamiltonian(prepared;free_parameters=paths)
    params=Dict("drive/amplitude"=>.4,"drive/duration"=>1.4,"bias/amplitude"=>.2)
    model_H=make_hamiltonian(prepared.model,gate;free_parameters=paths)
    device_H=make_hamiltonian(device,gate;free_parameters=paths)
    @test model_H(params,.2).data≈H(params,.2).data
    @test device_H(params,.2).data≈H(params,.2).data
    rebuilt=QD._update_gate_pulses(prepared.recipe,collect(pairs(params)))
    baseline=make_hamiltonian(prepared.model,rebuilt)
    for t in (0.,.2,.5,1.,1.2)
        @test H(params,t).data≈baseline(t).data
    end
    @test_throws ArgumentError make_hamiltonian(prepared;free_parameters=("drive/duration","drive/envelope/duration"))
    @test_throws ArgumentError make_hamiltonian(prepared;free_parameters=("drive/envelope",))
    @test_throws ArgumentError evolve(prepared;free_parameters=paths,params=Dict("drive/amplitude"=>.4))
    prepare=QD._compile_gate_preparation(prepared.recipe,prepared.parameters,paths)
    runtime=prepare(params)
    @test valtype(typeof(runtime.runtime))===Float64
    # Preserve real timing fields when a separate amplitude is complex.
    complex_params=Dict{String,Number}(params)
    complex_params["drive/amplitude"]=.4+.1im
    complex_runtime=prepare(complex_params)
    @test complex_runtime.runtime["drive/duration"] isa Real
    @test complex_runtime.runtime["drive/amplitude"]==.4+.1im
    @test runtime.duration==1.4
    bindings=QD._compile_gate_bindings(prepared.recipe,prepared.parameters,paths)
    callback=bindings[a]
    readonly=RuntimeGetindexOnly(runtime.runtime)
    @test @inferred(Union{Int,Float64},callback(readonly,.2)) isa Real
    @test callback(readonly,.2)≈first_pulse(.2;amplitude=.4,duration=1.4)
    _runtime_callback_allocations(callback,runtime.runtime)
    allocations=_runtime_callback_allocations(callback,runtime.runtime)
    @info "warm scalar gate callback allocations" bytes=allocations
    @test runtime.resolved[1].envelope.sigma≈.28
    selected=make_hamiltonian(prepared;free_parameters=(paths...,"drive/envelope/sigma"))
    explicit=merge(params,Dict("drive/envelope/sigma"=>.2))
    @test !(selected(explicit,.2).data≈H(params,.2).data)
    evolution=evolve(prepared;free_parameters=paths,params,abstol=1e-9,reltol=1e-9)
    @test evolution.recipe.duration==1.4
    @test getpath(evolution.recipe,"drive/amplitude")==.4
    @test getpath(evolution.recipe,"drive/envelope/sigma")≈.28
    @test evolution.solver.runtime_parameters==params
    extension_gate=GateRecipe(gate_recipe;terms=[term],controls=[Control(:drive,a,Pulse(RuntimeExtensionEnvelope(.3);duration=1.)),Control(:bias,b,second_pulse)])
    extension_prepared=build(device,extension_gate)
    extension_result=evolve(extension_prepared;free_parameters=("drive/amplitude",),params=Dict("drive/amplitude"=>.2))
    @test extension_result.recipe.duration==1.
    @test pulse_tstops(extension_result.recipe.controls[1].pulse)==[0.,.5,1.]
    stored=QuantumGate(:runtime,evolution.recipe)
    attach_artifact!(stored,:evolution,evolution)
    add_gate!(device,stored)
    mktempdir() do folder
        save_device(joinpath(folder,"runtime"),device)
        restored=get_gate(load_device(joinpath(folder,"runtime")),:runtime).artifacts[:evolution]
        @test restored.recipe.duration==1.4
        @test restored.solver.runtime_parameters==params
        @test getpath(restored.recipe,"drive/envelope/sigma")≈.28
        @test gate_matrix(restored).data≈gate_matrix(evolution).data
    end
end

@testset "controls default to deviations from nonzero idle" begin
    device=QuantumDevice(:default_relative)
    q=add_component!(device,make_qubit(:q;frequency=.7))
    target=q.variables["ν"]
    recipe=Recipe(device,[q])
    envelope=GaussianZero(.2;duration=1.)
    pulse_recipe=PulseRecipe(envelope;amplitude=.2,delay=.5)
    pulse=Pulse(pulse_recipe)
    for waveform in (pulse,pulse_recipe)
        control=Control(:bias,target,waveform)
        @test control.relative===true
        prepared=build(device,GateRecipe(recipe;controls=[control],duration=2.))
        H=make_hamiltonian(prepared)
        expected=make_hamiltonian(prepared.model,[target])
        for t in (0.,.5,1.,1.5,2.)
            @test H(nothing,t)≈expected(Dict(target=>(t->.7+pulse(t))),t)
        end
        @test check_endpoints(prepared;atol=1e-14)
        absolute=Control(:bias,target,waveform;relative=false)
        absolute_H=make_hamiltonian(prepared.model,GateRecipe(recipe;controls=[absolute],duration=2.))
        @test absolute_H(nothing,1.)≈expected(Dict(target=>pulse),1.)
        @test !(absolute_H(nothing,0.)≈H(nothing,0.))
        input=ControlInput(:line,:voltage)
        @test_throws ArgumentError Control(:voltage,input,waveform)
        @test Control(:voltage,input,waveform;relative=false).relative===false
    end
end

@testset "explicit and referenced control baselines" begin
    QD=QuantumDevices
    device=QuantumDevice(:referenced_baselines)
    q=add_component!(device,make_qubit(:q;frequency=.7))
    a,b=Symbolics.variable.((:baseline_a,:baseline_b))
    recipe=Recipe(device,[q];parameters=Dict(a=>.1,b=>.4))
    terms=[Interaction(:a,a*recipe.inputs.q.operators.x),Interaction(:b,b*recipe.inputs.q.operators.z)]
    pulse=Pulse(Constant(;duration=1.);amplitude=.2,delay=.5)
    other=Control(:other,b,Pulse(Constant(;duration=2.);amplitude=3.);relative=false)
    for selector in (.4,b,string(b),Symbol(string(b)))
        control=Control(:drive,a,pulse;relative=selector)
        gate=GateRecipe(recipe;terms,controls=[control,other],duration=2.)
        prepared=build(device,gate)
        bindings=QD._compile_gate_bindings(prepared.recipe,prepared.parameters,())
        @test bindings[a](nothing,0.)≈.4
        @test bindings[a](nothing,1.)≈.6
        @test bindings[b](nothing,1.)≈3.
        expected=make_hamiltonian(prepared.model)+.6prepared.model.operators[OperatorRef(:q,:x)]+3prepared.model.operators[OperatorRef(:q,:z)]
        @test make_hamiltonian(prepared)(nothing,1.)≈expected
        @test isequal(setpath(gate,"drive/amplitude",.3).controls[1].relative,control.relative)
        writer=QD.RecordWriter()
        record=QD._encode_record(control,writer,"baseline")
        reader=QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
        @test isequal(QD._decode_record(record,reader,"baseline").relative,control.relative)
    end
    invalid_gate=GateRecipe(recipe;terms,controls=[Control(:drive,a,pulse;relative="missing_baseline")],duration=2.)
    @test_throws ArgumentError build(device,invalid_gate)
    values=QD.ParameterValues(Dict(a=>.1,b=>.4))
    for selector in ("missing_baseline",Symbolics.variable(:missing_baseline))
        @test_throws ArgumentError QD._compiled_control_waveform(Control(:a,a,pulse;relative=selector),values,())
    end
    @test_throws ArgumentError QD._compiled_control_waveform(Control(:a,a,pulse;relative=b),QD.ParameterValues(Dict(a=>.1,b=>missing)),())
    first=Symbolics.variable(:ambiguous_baseline;T=Real)
    second=Symbolics.variable(:ambiguous_baseline;T=Float64)
    ambiguous=QD.ParameterValues(Dict(first=>.1,second=>.2))
    @test_throws ArgumentError QD._compiled_control_waveform(Control(:a,a,pulse;relative="ambiguous_baseline"),ambiguous,())
    @test QD._compiled_control_waveform(Control(:a,a,pulse;relative=first),ambiguous,())(nothing,0.)≈.1
    for invalid in (Inf,NaN,a+b,nothing)
        @test_throws ArgumentError Control(:a,a,pulse;relative=invalid)
    end
    input=ControlInput(:line,:voltage)
    @test QD._compiled_control_waveform(Control(:v,input,pulse;relative=.3),values,())(nothing,1.)≈.5
    for invalid in (true,b,string(b),.3im)
        @test_throws ArgumentError Control(:v,input,pulse;relative=invalid)
    end
    for (policy,baseline) in ((true,1),(false,0))
        left=GateRecipe(recipe;terms,controls=[Control(:a,a,pulse;relative=policy)],duration=2.)
        right=GateRecipe(recipe;terms,controls=[Control(:a,a,pulse;relative=baseline)],duration=2.)
        @test_throws ArgumentError QuantumGate(:left,left)+QuantumGate(:right,right)
    end
end

@testset "relative controls keep numerical runtime deviations" begin
    QD=QuantumDevices
    device=QuantumDevice(:relative_runtime)
    q=add_component!(device,make_qubit(:q;frequency=.7))
    target=q.variables["ν"]
    recipe=Recipe(device,[q])
    child=Pulse(Constant(;duration=1.);amplitude=.2,offset=.03,delay=.5)
    nested=PulseSequence(PulseSequence(child;offset=.04,delay=.5);offset=.05,delay=.5)
    control=Control(:bias,target,nested;relative=true)
    relative=GateRecipe(recipe;controls=[control],duration=3.)
    absolute=GateRecipe(recipe;controls=[Control(:bias,target,nested;relative=false)],duration=3.)
    prepared=build(device,relative)
    parameters=prepared.parameters
    relative_callback=QD._compile_gate_bindings(prepared.recipe,parameters,())[target]
    absolute_callback=QD._compile_gate_bindings(absolute,parameters,())[target]
    for t in (0.,.5,1.,1.25,1.5,2.,2.5,3.)
        @test relative_callback(nothing,t)≈.7+nested(t)
        @test absolute_callback(nothing,t)≈nested(t)
    end
    paths=("bias/offset","bias/pulses/1/pulses/1/offset")
    runtime_parameters=Dict(paths[1]=>.08,paths[2]=>.09)
    runtime=QD._compile_gate_preparation(prepared.recipe,parameters,paths)(runtime_parameters)
    effective=QD._effective_runtime_recipe(prepared.recipe,runtime.resolved)
    @test effective.controls[1].relative===true
    @test effective.controls[1].pulse.offset==.08
    @test effective.controls[1].pulse.pulses[1].pulses[1].offset==.09
    H=make_hamiltonian(prepared;free_parameters=paths)
    replay=make_hamiltonian(prepared.model,effective)
    for t in (0.,1.,1.75,3.)
        @test H(runtime_parameters,t)≈replay(nothing,t)
    end
    @test setpath(relative,"bias/offset",.1).controls[1].relative===true
    @test QD._update_gate_pulses(relative,["bias/offset"=>.1]).controls[1].relative===true
    @test_throws ArgumentError Control(:bias,target,child;relative=nothing)
    @test_throws ArgumentError Control(:bias,ControlInput(:line,:voltage),child;relative=true)
    merged=QuantumGate(:left,relative)+QuantumGate(:right,relative)
    @test length(merged.controls)==1
    @test merged.controls[1].relative===true
    @test_throws ArgumentError QuantumGate(:left,relative)+QuantumGate(:right,absolute)
    add_recipe!(device,:idle,recipe)
    named=GateRecipe(:idle;controls=[control],duration=3.)
    @test QD.capture_gate(device,named).controls[1].relative===true
    writer=QD.RecordWriter()
    record=QD._encode_record(control,writer,"relative")
    reader=QD.RecordReader(writer.recipes,writer.arrays,Dict(),Set(),Dict(),Dict())
    @test QD._decode_record(record,reader,"relative").relative===true
    legacy=QD._encode_record(Control(:bias,target,child;relative=false),writer,"legacy")
    @test QD._decode_record(legacy,reader,"absolute").relative===false
    delete!(legacy["fields"],"relative")
    for (mode,expected) in ((:absolute,false),(:relative,true))
        legacy["fields"]["mode"]=QD._encode_record(mode,writer,"legacy mode")
        @test QD._decode_record(legacy,reader,"legacy mode").relative===expected
    end
    legacy["fields"]["mode"]=QD._encode_record(:invalid,writer,"invalid mode")
    @test_throws ArgumentError QD._decode_record(legacy,reader,"invalid mode")
    delete!(legacy["fields"],"mode")
    @test QD._decode_record(legacy,reader,"legacy").relative===false
    old_fields=(envelope=child.envelope,carrier=nothing,amplitude=.2,offset=target,delay=0.)
    error=try QD._restore_pulse_fields(:pulse_recipe,3,old_fields);nothing catch err;err end
    @test error isa ArgumentError
    @test occursin("relative=true",sprint(showerror,error))
end

@testset "relative gate evolution survives public bundle replay" begin
    QD=QuantumDevices
    device=QuantumDevice(:relative_replay)
    q=add_component!(device,make_qubit(:q;frequency=.7))
    recipe=Recipe(device,[q])
    drive=Symbolics.variable(:relative_replay_drive)
    recipe.overrides[drive]=.12
    term=Interaction(:drive,drive*recipe.inputs.q.operators.x)
    pulse=Pulse(Constant(;duration=.12);amplitude=.2,offset=.03,delay=.02)
    relative=GateRecipe(recipe;terms=[term],controls=[Control(:drive,drive,pulse;relative=true)],duration=.18)
    absolute=GateRecipe(recipe;terms=[term],controls=[Control(:drive,drive,setpath(pulse,"offset",.15);relative=false)],duration=.18)
    prepared=build(device,relative)
    settings=(;saveat=[0.,.01,.08,.16,.18],abstol=1e-10,reltol=1e-10)
    evolution=evolve(prepared;settings...)
    expected=evolve(build(device,absolute);settings...)
    @test evolution.times==expected.times
    @test all(U.data≈V.data for (U,V) in zip(evolution.propagators,expected.propagators))
    params=Dict("drive/amplitude"=>.25,"drive/offset"=>.04)
    runtime=evolve(prepared;free_parameters=Tuple(keys(params)),params,settings...)
    @test runtime.recipe.controls[1].relative===true
    @test runtime.recipe.controls[1].pulse.offset==.04
    mktempdir() do directory
        folder=save(QuantumGate(:relative,runtime.recipe);path=directory)
        restored=QD.load(folder)
        @test restored.controls[1].relative===true
        @test restored.controls[1].pulse.offset==.04
        H=make_hamiltonian(prepared;free_parameters=Tuple(keys(params)))
        replay_H=make_hamiltonian(prepared.model,restored)
        for t in (.01,.08,.16)
            @test replay_H(nothing,t)≈H(params,t)
        end
        replay=evolve(build(device,restored.recipe);settings...)
        @test replay.times==runtime.times
        @test all(U.data≈V.data for (U,V) in zip(replay.propagators,runtime.propagators))
    end
end

@testset "Exact sequence stops in gate preparation" begin
    QD=QuantumDevices
    device=QuantumDevice(:fractional_stops)
    q=add_component!(device,make_qubit(:q;frequency=.7))
    recipe=Recipe(device,[q])
    pulse=PulseSequence(Pulse(Constant(;duration=.1);amplitude=0.),Pulse(Constant(;duration=.2);amplitude=.2);delay=.4)
    gate=GateRecipe(recipe;controls=[Control(:bias,q.variables["ν"],pulse)])
    prepared=build(device,gate)
    @test last(pulse_tstops(prepared))==gate.duration
    @test all(t<=gate.duration for t in pulse_tstops(prepared))
    @test_throws ArgumentError check_endpoints(prepared)
    paths=("bias/pulses/2/duration",)
    runtime=QD._compile_gate_preparation(prepared.recipe,prepared.parameters,paths)(Dict(paths[1]=>.25))
    effective=QD._effective_runtime_recipe(prepared.recipe,runtime.resolved)
    stops=pulse_tstops(effective.controls[1].pulse,runtime.resolved[1])
    @test last(stops)==runtime.duration==effective.duration
    @test all(t<=runtime.duration for t in stops)
    @test_throws ArgumentError check_endpoints(prepared.model,effective)
end
