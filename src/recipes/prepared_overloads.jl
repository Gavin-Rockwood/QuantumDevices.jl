# Device-aware entry points materialize the same ordinary recipe tree.
build(device::QuantumDevice, recipe::PreparedRecipe; kwargs...) =
    build(device,materialize_recipe(device,recipe);kwargs...)
build(device::QuantumDevice, recipe::PreparedRecipe, parameters; kwargs...) =
    build(device,recipe;parameters,kwargs...)
derive(device::QuantumDevice, recipe::PreparedRecipe) = derive(device,materialize_recipe(device,recipe))
get_hamiltonian(device::QuantumDevice, recipe::PreparedRecipe) = get_hamiltonian(device,materialize_recipe(device,recipe))
graph(device::QuantumDevice, recipe::PreparedRecipe) = graph(device,materialize_recipe(device,recipe))
bake(device::QuantumDevice, recipe::PreparedRecipe; kwargs...) =
    bake(device,materialize_recipe(device,recipe);kwargs...)
