"""
    detach(device, gate::QuantumGate)
    detach(device, gate::GateRecipe)
    detach(device, recipe::Union{Recipe,Symbol})

Return an independent, self-contained definition with registered recipe names
resolved in `device`. The device and source object are unchanged. Working gate
controls, metadata, artifacts and calibration are copied independently; detaching
never builds a model or runs an evolution. Historical calibration keeps its own
captured definition. Ordinary callable bindings retain their existing identity.
"""
detach(device::QuantumDevice,recipe::Union{Recipe,Symbol}) = copy_recipe_tree(device,recipe,true)

function detach(device::QuantumDevice,gate::GateRecipe)
    captured = capture_gate(device,gate)
    source = gate.model_recipe isa Symbol ? device.recipes[gate.model_recipe] : gate.model_recipe
    old_scope = source isa CompositeRecipe ? source.scope : nothing
    new_scope = captured.model_recipe isa CompositeRecipe ? captured.model_recipe.scope : nothing
    # Preserve the original term defaults, including missing drive baselines.
    # Device-aware capture above validates scope and ownership before this copy.
    terms = RecipeVector([copy_interaction(term,true;old_scope,new_scope) for term in gate.terms])
    return GateRecipe(captured.model_recipe,captured.controls,terms,captured.duration,
        captured.metadata,captured.duration_policy)
end

function detach(device::QuantumDevice,gate::QuantumGate)
    return QuantumGate(gate.name,detach(device,gate.recipe),deepcopy(gate.calibration),
        deepcopy(gate.metadata),deepcopy(gate.artifacts))
end
