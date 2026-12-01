# Run fixture creation and measurement in separate Julia processes; see README.md.
function report_timing(label, result)
    println(label, ": seconds=", result.time, " compile=", result.compile_time,
        " recompile=", result.recompile_time, " bytes=", result.bytes)
    return result.value
end

length(ARGS) in (2, 3, 4) || error("usage: load_device.jl create|measure FOLDER [COUNT] [independent|combined]")
mode, folder = ARGS[1:2]
folder = abspath(folder)
count = length(ARGS) >= 3 ? parse(Int, ARGS[3]) : nothing
isnothing(count) || count > 0 || error("COUNT must be positive")
shape = length(ARGS) == 4 ? ARGS[4] : "independent"
shape in ("independent", "combined") || error("unknown fixture shape: $shape")
report_timing("using QuantumDevices", @timed @eval using QuantumDevices)

if mode == "create"
    count = isnothing(count) ? 1 : count
    device = QuantumDevice(:load_latency; metadata = (; sample = collect(1.0:16.0)))
    for index in 1:count
        name = Symbol("q", index)
        qubit = make_transmon(name; EC = .2, EJ = 15., dimension = 5)
        add_component!(device, qubit)
        recipe = Recipe(device, [qubit]; initial_dims = Dict(qubit => 3), states = Dict(qubit => 0:1))
        add_recipe!(device, Symbol("model", index), recipe)
        pulse = Pulse(GaussianZero(.02; duration = .1); duration = .1, amplitude = .1)
        gate = QuantumGate(Symbol("X", index), GateRecipe(recipe;
            controls = [Control(:drive, qubit.variables["ng"], pulse)]))
        add_gate!(device, gate)
    end
    if shape == "combined"
        qubits = [device.components[Symbol("q", index)] for index in 1:count]
        combined = Recipe(device, qubits;
            initial_dims = Dict(qubit => 3 for qubit in qubits),
            states = Dict(qubit => 0:1 for qubit in qubits))
        add_recipe!(device, :combined, combined)
    end
    println(save_device(folder, device))
elseif mode == "measure"
    device = report_timing("load_device cold", @timed @eval load_device($folder))
    report_timing("load_device warm", @timed @eval load_device($folder))
    if !isnothing(count)
        @assert length(device.components) == length(device.gates) == count
        @assert length(device.recipes) == count + (shape == "combined")
        if shape == "combined"
            @assert length(device.recipes[:combined].components) == count
        end
        for index in 1:count
            @assert haskey(device.components, Symbol("q", index))
            @assert haskey(device.recipes, Symbol("model", index))
            @assert get_gate(device, Symbol("X", index)).name == Symbol("X", index)
        end
    end
    manifest = QuantumDevices.YAML.load_file(joinpath(folder, "device.yaml"))
    recipe_nodes = length(manifest["recipe_nodes"])
    if !isnothing(count)
        @assert recipe_nodes >= count
    end
    files = sum(length(names) for (_, _, names) in walkdir(folder))
    bytes = sum(filesize(joinpath(root, name)) for (root, _, names) in walkdir(folder) for name in names)
    println("bundle: components=", length(device.components), " recipes=", length(device.recipes),
        " gates=", length(device.gates), " recipe nodes=", recipe_nodes,
        " files=", files, " bytes=", bytes)
else
    error("unknown mode: $mode")
end
