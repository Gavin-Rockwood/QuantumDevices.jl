# Compare definitions, never sampled pulse values or compiled closure identities.
_gate_definition_equal(a,b) = typeof(a) === typeof(b) && _gate_definition_fields(a,b)
_gate_definition_fields(a::Function,b::Function) = a === b
_gate_definition_fields(a::Number,b::Number) = isequal(a,b)
_gate_definition_fields(a::Union{Symbol,AbstractString,Nothing},b) = isequal(a,b)
_gate_definition_fields(a::AbstractDict,b) = keys(a) == keys(b) &&
    all(_gate_definition_equal(a[k],b[k]) for k in keys(a))
_gate_definition_fields(a::AbstractArray,b) = size(a) == size(b) &&
    all(_gate_definition_equal(x,y) for (x,y) in zip(a,b))
_gate_definition_fields(a::Tuple,b) = length(a) == length(b) &&
    all(_gate_definition_equal(x,y) for (x,y) in zip(a,b))
_gate_definition_fields(a,b) = fieldcount(typeof(a)) == 0 ? isequal(a,b) :
    all(_gate_definition_equal(getfield(a,i),getfield(b,i)) for i in 1:fieldcount(typeof(a)))

_gate_merge_error(detail) = throw(ArgumentError("cannot merge gates: $detail"))
function _check_merge_models(a,b)
    if a isa Symbol || b isa Symbol
        isequal(a,b) || _gate_merge_error("model endpoints differ; use compatible concrete model recipes")
        return nothing
    end
    (a isa Leaf && b isa Leaf) || (a isa CompositeRecipe && b isa CompositeRecipe) ||
        (a isa Combine && b isa Combine) || _gate_merge_error("model recipe kinds differ")
    left_procedure, right_procedure = recipe_procedure(a), recipe_procedure(b)
    isequal(isnothing(left_procedure) ? nothing : procedure_key(left_procedure),
        isnothing(right_procedure) ? nothing : procedure_key(right_procedure)) ||
        _gate_merge_error("symbolic procedures differ")
    _gate_definition_equal(a.control_maps,b.control_maps) || _gate_merge_error("control maps differ")
    if a isa Leaf
        a.component == b.component && a.dimension == b.dimension &&
            _gate_definition_equal(a.generators,b.generators) || _gate_merge_error("leaf component, dimension, or generators differ")
        return nothing
    end
    a.dressing == b.dressing && _gate_definition_equal(_reuse_options(a),_reuse_options(b)) ||
        _gate_merge_error("model dressing choices differ")
    if a isa CompositeRecipe
        a.components == b.components && a.states == b.states && keys(a.inputs) == keys(b.inputs) ||
            _gate_merge_error("model components, input order, or retained states differ")
        for (left,right) in zip(values(a.inputs),values(b.inputs))
            left.owners == right.owners && left.operator_names == right.operator_names ||
                _gate_merge_error("model input $(left.name) differs")
        end
    end
    length(a.interactions) == length(b.interactions) || _gate_merge_error("static interactions differ")
    for (left,right) in zip(a.interactions,b.interactions)
        if left isa Interaction && right isa Interaction
            isequal(_reuse_bound_expression(left.expression,a),_reuse_bound_expression(right.expression,b)) ||
                _gate_merge_error("static interaction expressions differ")
        else
            isequal(left,right) || _gate_merge_error("named static interactions differ")
        end
    end
    left_inputs,right_inputs = recipe_inputs(a),recipe_inputs(b)
    length(left_inputs) == length(right_inputs) || _gate_merge_error("model input counts differ")
    for (left,right) in zip(left_inputs,right_inputs)
        left.name == right.name && left.states == right.states || _gate_merge_error("model input selections differ")
        _check_merge_models(left.recipe,right.recipe)
    end
    return nothing
end

_merge_has_defaults(::Symbol) = false
_merge_has_defaults(r::Leaf) = !isnothing(r.input_defaults)
_merge_has_defaults(r::Recipe) = all(x -> _merge_has_defaults(x.recipe),recipe_inputs(r))
function _merge_resolved_values(recipe)
    resolved = resolve_recipe_inputs(recipe.model_recipe, Dict(); extra_terms=recipe.terms,
        expressions=DeviceExpr[physical_expression(t.expression) for t in recipe.terms])
    require_resolved_inputs(resolved)
    return resolved.values
end

function _merge_reference_values(a,b)
    if _merge_has_defaults(a.model_recipe) && _merge_has_defaults(b.model_recipe)
        left = _merge_resolved_values(a)
        right = _merge_resolved_values(b)
        result = Dict{Num,Number}(left)
        for (variable,value) in right
            haskey(result,variable) && !isequal(result[variable],value) &&
                _gate_merge_error("reference value for $variable differs")
            result[variable] = value
        end
        return result
    end
    # Uncaptured leaves/named upstreams cannot supply their static defaults.
    # Require identical assignments; extra drive defaults can live on Interactions.
    function compare(left,right)
        left isa Symbol && return nothing
        if left isa Leaf
            _gate_definition_equal(left.input_defaults,right.input_defaults) ||
                _gate_merge_error("uncaptured model defaults differ; capture compatible models first")
        end
        isequal(recipe_parameter_values(left),recipe_parameter_values(right)) ||
            _gate_merge_error("uncaptured model assignments differ; use compatible captured recipes or put extra drive defaults on their Interactions")
        for (l,r) in zip(recipe_inputs(left),recipe_inputs(right))
            compare(l.recipe,r.recipe)
        end
        return nothing
    end
    compare(a.model_recipe,b.model_recipe)
    return nothing
end

function _merge_explicit_overrides!(dest::Recipe, source::Recipe)
    function visit(left, right, downstream, path)
        assignments = left.overrides
        for (variable, value) in right.overrides
            if haskey(assignments, variable)
                isequal(assignments[variable], value) || variable in downstream ||
                    _gate_merge_error("explicit assignment for $variable differs at $path")
            else
                assignments[variable] = value
            end
        end
        inherited = union(downstream, keys(assignments))
        for (l, r) in zip(recipe_inputs(left), recipe_inputs(right))
            visit(l.recipe, r.recipe, inherited, (path..., l.name))
        end
        return nothing
    end
    visit(dest, source, Set{Num}(), ())
    return dest
end

function _gate_control_definitions(gate)
    definitions = Dict{Num,Any}()
    for control in gate.controls
        if control.target isa Num
            haskey(definitions,control.target) && _gate_merge_error("physical control target $(control.target) is routed more than once")
            definitions[control.target] = (_control_relative_key(control.relative),control.pulse.recipe)
        else
            gate.model_recipe isa Symbol && _gate_merge_error("mapped controls on named endpoints require a concrete recipe")
            address = control.target
            maps = gate.model_recipe.control_maps
            haskey(maps,address.mapname) || _gate_merge_error("unknown control map $(address.mapname)")
            map = maps[address.mapname]
            inputs = Tuple(begin
                matches = [c for c in gate.controls if isequal(c.target,ControlInput(map.name,input))]
                length(matches) == 1 || _gate_merge_error("map $(map.name) requires one control for input $input")
                control=only(matches)
                (_control_relative_key(control.relative),control.pulse.recipe)
            end for input in map.inputs)
            for target in map.outputs
                haskey(definitions,target) && !_gate_definition_equal(definitions[target],(map,inputs)) &&
                    _gate_merge_error("controls share physical target $target")
                definitions[target] = (map,inputs)
            end
        end
    end
    return definitions
end

function _merge_local_name(name,used,owner)
    candidate = Symbol(owner,"_",name)
    index = 2
    while candidate in used
        candidate = Symbol(owner,"_",name,"_",index)
        index += 1
    end
    return candidate
end

"""
    gate_1 + gate_2

Merge two compatible working `QuantumGate`s into a new ordinary `QuantumGate`.
Controls start together, retain their original pulses, and use the longer gate's
duration. Physical control targets must be disjoint, except structurally identical
pulse definitions coalesce. Local control and term names are prefixed with their
source gate name; numeric suffixes resolve any remaining collisions.
Identical physical added terms count once; the shared static model is retained once.

No model is built or propagated. The result has no calibration result and can be
used with `make_hamiltonian(idle_model, gate_1 + gate_2)` when the cached model
already contains the complete operator products required by both gates.
Implicit reference defaults remain implicit. Explicit assignments retain their
original scope. Shared input identities must have equal effective reference values.
For example, two inherited 5-GHz defaults allow compatible reuse at 4.8 GHz. An
explicit 5-GHz assignment rejects that reuse. Historical merged definitions keep
their stored overrides. Recreate them from source gates to restore inheritance.
"""
function Base.:+(a::QuantumGate,b::QuantumGate)
    _check_merge_models(a.model_recipe,b.model_recipe)
    left,right = _gate_control_definitions(a),_gate_control_definitions(b)
    for target in intersect(keys(left),keys(right))
        _gate_definition_equal(left[target],right[target]) ||
            _gate_merge_error("physical control target $target conflicts between gates $(a.name) and $(b.name)")
    end
    reference = _merge_reference_values(a.recipe,b.recipe)
    model = a.model_recipe isa Symbol ? a.model_recipe : draft(a.model_recipe)
    isnothing(reference) || _merge_explicit_overrides!(model,b.model_recipe)
    controls = Control[]
    names = Set{Symbol}()
    for gate in (a,b), control in gate.controls
        any(c -> isequal(c.target,control.target),controls) && continue
        name = _merge_local_name(control.name,names,gate.name)
        push!(names,name)
        push!(controls,Control(name,control.target,deepcopy(control.pulse);relative=control.relative))
    end
    terms = Interaction[]
    names = Set{Symbol}()
    for gate in (a,b), term in gate.terms
        expression = physical_expression(term.expression)
        duplicate = findfirst(t -> isequal(_reuse_expression_content(t.expression),_reuse_expression_content(expression)),terms)
        if !isnothing(duplicate)
            previous = terms[duplicate]
            defaults = Dict(previous.defaults)
            for (variable,value) in term.defaults
                if haskey(defaults,variable) && !ismissing(defaults[variable]) && !ismissing(value)
                    isequal(defaults[variable],value) || _gate_merge_error("added-term default for $variable differs")
                end
                !ismissing(value) && (defaults[variable] = value)
            end
            terms[duplicate] = Interaction(previous.name,expression;defaults,metadata=previous.metadata)
            continue
        end
        name = _merge_local_name(term.name,names,gate.name)
        push!(names,name)
        push!(terms,Interaction(name,expression;defaults=Dict(term.defaults),metadata=deepcopy(term.metadata)))
    end
    recipe = GateRecipe(model;controls,terms,duration=max(a.duration,b.duration))
    if !isnothing(reference)
        isequal(_merge_resolved_values(recipe), reference) ||
            _gate_merge_error("merged reference values differ")
    end
    return QuantumGate(Symbol(a.name,"_plus_",b.name),recipe)
end
