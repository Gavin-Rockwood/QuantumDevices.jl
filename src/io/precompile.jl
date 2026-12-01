using PrecompileTools: @setup_workload, @compile_workload

# Cache portable builtin persistence, including dynamically dispatched decoders.
# Temporary files belong only to package precompilation, never normal imports.
@setup_workload begin
    root = mktempdir()
    try
        @compile_workload begin
            device = QuantumDevice(:precompile_device; metadata = (; sample = [0.0, 1.0]))
            qubit = make_transmon(:q; EC = .2, EJ = 15., dimension = 5)
            add_component!(device, qubit)
            recipe = Recipe(device, [qubit]; initial_dims = Dict(qubit => 3), states = Dict(qubit => 0:1))
            add_recipe!(device, :model, recipe)
            pulse = Pulse(GaussianZero(.02; duration = .1); duration = .1, amplitude = .1)
            gate = QuantumGate(:X, GateRecipe(recipe;
                controls = [Control(:drive, qubit.variables["ng"], pulse)]))
            add_gate!(device, gate)
            folder = save_device(joinpath(root, "device"), device)
            load_device(folder)
            load(folder)
        end
    finally
        rm(root; recursive = true)
    end
end
