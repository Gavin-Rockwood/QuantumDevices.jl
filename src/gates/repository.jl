# Gate paths belong to the repository, independently of a gate's own name.
function _gate_path(path)
    result = path isa Symbol ? (path,) : path isa Tuple ? path : ()
    !isempty(result) && all(x -> x isa Symbol,result) || throw(ArgumentError("gate path must be a Symbol or nonempty tuple of Symbols"))
    return result
end
function _validate_gate_repository(repository, active=Base.IdSet())
    repository in active && throw(ArgumentError("cyclic gate repository"))
    push!(active,repository)
    for (key,value) in repository
        key isa Symbol || throw(ArgumentError("gate repository keys must be Symbols"))
        value isa QuantumGate || value isa Dict || throw(ArgumentError("gate repository values must be gates or dictionaries"))
        value isa Dict && _validate_gate_repository(value,active)
    end
    delete!(active,repository)
    return repository
end
"""Return the gate at a Symbol or nested tuple path; groups and missing paths error."""
function get_gate(device::QuantumDevice,path)
    node = device.gates
    for key in _gate_path(path)
        node isa AbstractDict && haskey(node,key) || throw(ArgumentError("unknown gate path: $path"))
        node = node[key]
    end
    node isa QuantumGate || throw(ArgumentError("gate path names a group: $path"))
    return node
end
function _gate_parent!(repository,path)
    node=repository
    for key in path[1:end-1]
        haskey(node,key) || (node[key]=Dict{Symbol,Union{Dict,QuantumGate}}())
        node[key] isa Dict || throw(ArgumentError("gate parent is a leaf: $key"))
        node=node[key]
    end
    return node
end
# Copy dictionary structure only, retaining leaf identity during preflight.
_gate_tree_copy(repository) = Dict{Symbol,Union{Dict,QuantumGate}}(k=>(v isa Dict ? _gate_tree_copy(v) : v) for (k,v) in repository)
function _insert_gate!(repository,path,gate;replace=false)
    parent=_gate_parent!(repository,path)
    existing=haskey(parent,last(path))
    replace ? (existing && parent[last(path)] isa QuantumGate || throw(ArgumentError("replacement requires an existing gate"))) :
        (!existing || throw(ArgumentError("gate destination already exists")))
    parent[last(path)]=gate
    return repository
end
# Gate-only coefficient assignments belong to the added interactions, rather
# than the shared model. Resolve before removing them to preserve scoped values.
function _remove_gate_only_overrides!(recipe,variables)
    for variable in variables
        delete!(recipe.overrides,variable)
    end
    recipe isa Leaf && return recipe
    for input in recipe_inputs(recipe)
        _remove_gate_only_overrides!(input.recipe,variables)
    end
    return recipe
end

function _gate_registration_plan(device,gate)
    validate_component_input_defaults(device.components)
    components = Dict{Symbol,Component}()
    captured = capture_gate(device,gate.recipe;frozen=false,components)
    expressions = DeviceExpr[physical_expression(term.expression) for term in captured.terms]
    resolution = resolve_recipe_inputs(captured.model_recipe,components;
        extra_terms=captured.terms,expressions)
    # Named references are already registered; validate them without recapturing
    # their definition into the working gate or touching historical calibration.
    gate.recipe.model_recipe isa Symbol && return (;recipe=gate.recipe,name=nothing,model=nothing)

    model_variables = recipe_input_variables(captured.model_recipe,components)
    gate_variables = Set{Num}(v for term in captured.terms for v in values(term.variables))
    extra_only = setdiff(gate_variables,model_variables)
    terms = Interaction[]
    for (term,original_term) in zip(captured.terms,gate.recipe.terms)
        defaults = Dict{Num,Union{Missing,Number}}(original_term.defaults)
        owners = Set(ref.owner for ref in refs(physical_expression(term.expression),:op))
        assignments = scoped_gate_assignments(captured.model_recipe,
            Set(values(term.variables)),owners,Dict())
        for variable in intersect(Set(values(term.variables)),extra_only)
            isempty(assignments[variable]) || (defaults[variable] = resolution.values[variable])
        end
        push!(terms,Interaction(term.name,physical_expression(term.expression),
            term.variables,defaults,term.metadata))
    end
    _remove_gate_only_overrides!(captured.model_recipe,extra_only)
    model = copy_recipe_tree(device,captured.model_recipe,true;components)
    resolve_recipe_inputs(model,components)
    haskey(device.recipes,model.name) && !recipe_equivalent(device.recipes[model.name],model) &&
        throw(ArgumentError("recipe name $(model.name) already has a different definition"))
    name = equivalent_recipe_name(device,model)
    new_model = isnothing(name)
    if new_model
        name = model.name
    end
    original = gate.recipe
    normalized = GateRecipe(name,original.controls,terms,original.duration,
        original.metadata,original.duration_policy)
    return (;recipe=normalized,name=new_model ? name : nothing,model=new_model ? model : nothing)
end

function _register_gate!(device,path,gate;replace=false)
    _validate_gate_repository(device.gates)
    keys = _gate_path(path)
    _insert_gate!(_gate_tree_copy(device.gates),keys,gate;replace)
    plan = _gate_registration_plan(device,gate)
    # All declaration and path validation completes before the public mutations.
    old_recipe = gate.recipe
    old_gates = _gate_tree_copy(device.gates)
    try
        isnothing(plan.name) || (device.recipes[plan.name] = plan.model)
        gate.recipe = plan.recipe
        _insert_gate!(device.gates,keys,gate;replace)
    catch
        gate.recipe = old_recipe
        isnothing(plan.name) || delete!(device.recipes,plan.name)
        empty!(device.gates)
        merge!(device.gates,old_gates)
        rethrow()
    end
    return gate
end

"""
Register a gate at a unique path, creating groups; `add_gate!(device,gate)` uses
its name. Concrete model recipes are captured in `device.recipes` and replaced
by their registered name, reusing an equivalent definition when available.
"""
function add_gate!(device::QuantumDevice,path,gate::QuantumGate)
    return _register_gate!(device,path,gate)
end
add_gate!(device::QuantumDevice,gate::QuantumGate)=add_gate!(device,gate.name,gate)
"""Explicitly replace an existing gate leaf without renaming the supplied gate."""
function replace_gate!(device::QuantumDevice,path,gate::QuantumGate)
    return _register_gate!(device,path,gate;replace=true)
end
"""Atomically move a gate leaf between repository paths, preserving object identity and snapshots."""
function move_gate!(device::QuantumDevice,source,destination)
    _validate_gate_repository(device.gates)
    src,dst=_gate_path(source),_gate_path(destination)
    gate=get_gate(device,src)
    src==dst && return gate
    prospective=_gate_tree_copy(device.gates)
    delete!(_gate_parent!(prospective,src),last(src))
    _insert_gate!(prospective,dst,gate)
    # All dictionary/type/path validation has completed before touching the original.
    old=_gate_tree_copy(device.gates)
    try
        empty!(device.gates);merge!(device.gates,prospective)
    catch
        empty!(device.gates);merge!(device.gates,old);rethrow()
    end
    return gate
end
"""Attach a named saved evolution, tracking result, model or calibration; never runs a simulation."""
function attach_artifact!(gate::QuantumGate,name::Symbol,artifact;replace=false)
    artifact isa Union{GateEvolution,TrackingResult,DressedStates,NumericalModel,CalibrationResult,_AnalysisArtifact} ||
        throw(ArgumentError("unsupported gate artifact $(typeof(artifact))"))
    !haskey(gate.artifacts,name) || replace || throw(ArgumentError("artifact already exists: $name"))
    gate.artifacts[name]=artifact
    return artifact
end
