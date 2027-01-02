# Compare basis-defining recipe content against captured provenance. Scopes are
# local binders, so compare their validated physical expressions, not gensyms.
_reuse_error(detail) = throw(ArgumentError("gate model recipe is incompatible with cached model: $detail; explicitly rebuild the model"))
function _check_reuse_scope(expression,recipe)
    issubset(expression_owners(expression), Set(recipe_owners(nothing,recipe))) ||
        _reuse_error("expression has operator spaces outside the model recipe")
    for ref in refs(expression, :op)
        if ref isa BoundOperatorRef
            recipe isa CompositeRecipe && ref.scope == recipe.scope &&
                haskey(recipe.inputs, ref.input) &&
                ref.physical.owner in recipe.inputs[ref.input].owners ||
                _reuse_error("operator has a foreign input scope")
        end
    end
    return nothing
end

# Canonical comparison content ignores local scope identities after checking them.
function _reuse_bound_expression(expression,recipe)
    _check_reuse_scope(expression,recipe)
    return _reuse_expression_content(physical_expression(expression))
end
_reuse_expression_content(x::DeviceExpr) = expression_key(x)
_reuse_expression_content(x) = x
function _reuse_defaults(current,previous,inherited)
    isnothing(current) && return nothing
    isnothing(previous) && _reuse_error("captured input defaults differ")
    for variable in union(keys(current),keys(previous))
        haskey(inherited,variable) && continue
        isequal(get(current,variable,missing),get(previous,variable,missing)) ||
            _reuse_error("captured reference default for $variable differs")
    end
    return nothing
end
function _reuse_interactions(a, b, left, right,inherited)
    length(a) == length(b) || _reuse_error("interaction count differs")
    for (x,y) in zip(a,b)
        x isa Interaction && y isa Interaction ||
            _reuse_error("named interactions cannot be resolved without a device")
        isequal(x.name,y.name) && isequal(x.variables,y.variables) &&
            isequal(_reuse_bound_expression(x.expression,left),_reuse_bound_expression(y.expression,right)) ||
            _reuse_error("interaction $(x.name) differs")
        _reuse_defaults(x.defaults,y.defaults,inherited)
    end
end
_reuse_options(recipe) = (; (k=>v for (k,v) in pairs(recipe.dressing_options)
    if !(k in (:thread_count,:dressed_threads,:tracking_threads)))...)
function _check_reuse_recipe(recipe, captured::ResolvedRecipe, downstream=Dict{Num,Number}(), known=Set(keys(captured.parameters)))
    recipe isa Symbol && _reuse_error("named recipe $recipe cannot be resolved without a device; supply device=... or a concrete recipe tree")
    saved = captured.definition
    (recipe isa Leaf && saved isa Leaf) || (recipe isa CompositeRecipe && saved isa CompositeRecipe) ||
        (recipe isa Combine && saved isa Combine) || _reuse_error("recipe kind differs")
    current_procedure, saved_procedure = recipe_procedure(recipe), recipe_procedure(saved)
    isequal(isnothing(current_procedure) ? nothing : procedure_key(current_procedure),
        isnothing(saved_procedure) ? nothing : procedure_key(saved_procedure)) ||
        _reuse_error("symbolic procedure declaration, bindings, assumptions, or mode differs")
    isnothing(current_procedure) || !isnothing(captured.derivation) ||
        _reuse_error("symbolic procedure derivation is missing")
    validate_overrides(recipe.overrides,known)
    inherited = merge(Dict{Num,Number}(recipe.overrides),downstream)
    for (variable,value) in inherited
        # Downstream assignments override upstream assignments exactly as in build.
        variable in known || _reuse_error("reference assignment for unknown parameter $variable")
        haskey(captured.parameters,variable) || continue
        isequal(value,captured.parameters[variable]) || _reuse_error("reference assignment for $variable differs")
    end
    if recipe isa Leaf
        isequal(recipe.component,saved.component) || _reuse_error("leaf component differs")
        isnothing(recipe.dimension) || isequal(recipe.dimension,saved.dimension) ||
            _reuse_error("leaf $(recipe.component) requests dimension $(recipe.dimension), captured dimension is $(saved.dimension)")
        Set(keys(recipe.generators)) == Set(keys(saved.generators)) || _reuse_error("generator choices differ")
        for (ref,generator) in recipe.generators
            other = saved.generators[ref]
            isequal(generator,other) ||
                _reuse_error("generator for $ref differs")
        end
        _reuse_defaults(recipe.input_defaults,saved.input_defaults,inherited)
        return nothing
    end
    isequal(recipe.dressing,saved.dressing) && isequal(_reuse_options(recipe),_reuse_options(saved)) ||
        _reuse_error("dressing choices differ")
    if recipe isa CompositeRecipe
        isequal(recipe.free,saved.free) && isequal(recipe.at,saved.at) ||
            _reuse_error("projection free parameters or reference values differ")
        isequal(recipe.components,saved.components) && isequal(recipe.states,saved.states) &&
            keys(recipe.inputs) == keys(saved.inputs) || _reuse_error("components, input order, or state selections differ")
        for (a,b) in zip(values(recipe.inputs),values(saved.inputs))
            isequal(a.name,b.name) && isequal(a.owners,b.owners) && isequal(a.operator_names,b.operator_names) ||
                _reuse_error("input binding $(a.name) differs")
        end
    else
        length(recipe.inputs) == length(saved.inputs) || _reuse_error("input count differs")
        for (a,b) in zip(recipe.inputs,saved.inputs)
            isequal(a.name,b.name) && isequal(a.states,b.states) || _reuse_error("input selection differs")
        end
    end
    _reuse_interactions(recipe.interactions,saved.interactions,recipe,saved,inherited)
    bindings = recipe isa CompositeRecipe ? collect(values(recipe.inputs)) : recipe.inputs
    length(bindings) == length(captured.inputs) || _reuse_error("upstream tree differs")
    for (binding,upstream) in zip(bindings,captured.inputs)
        isequal(binding.name,first(upstream)) || _reuse_error("upstream input order differs")
        _check_reuse_recipe(binding.recipe,last(upstream),inherited,known)
    end
    return nothing
end

_has_derivation(captured) = !isnothing(captured.derivation) || any(input -> _has_derivation(last(input)),captured.inputs)

# Reconstruct only the defining input from current declarations and saved child
# outputs. Comparing provenance must never execute the symbolic procedure.
function _check_reuse_derivation_sources(recipe, captured, components)
    if recipe isa Leaf
        return components[recipe.component].hamiltonian
    end
    bindings = recipe_inputs(recipe)
    children = [_check_reuse_derivation_sources(binding.recipe,last(saved),components)
        for (binding,saved) in zip(bindings,captured.inputs)]
    interactions = physical_expression.([term.expression for term in recipe.interactions])
    input = foldl(+,interactions;init=foldl(+,children))
    record = captured.derivation
    isnothing(record) && return input
    isequal(expression_key(input),expression_key(record.input)) ||
        _reuse_error("recorded symbolic procedure input differs from current device declarations")
    systems = procedure_systems(recipe_procedure(recipe),components,recipe_owners(nothing,recipe))
    isequal(procedure_value_key(map(procedure_system_record,systems)),procedure_value_key(record.systems)) ||
        _reuse_error("recorded symbolic procedure operator declarations differ")
    return record.expanded
end

# Reuse only captured products/reference values; no model or projection is built.
function _reuse_gate_data(model,gate)
    known = union(Set(keys(model.parameters)),Set{Num}(variable for term in gate.terms for variable in values(term.variables)))
    _check_reuse_recipe(gate.model_recipe,model.recipe,Dict{Num,Number}(),known)
    extra = DeviceExpr[]
    for term in gate.terms
        _check_reuse_scope(term.expression,gate.model_recipe)
        push!(extra,physical_expression(term.expression))
    end
    missing_sites = Dict{Num,Vector{Tuple}}()
    resolved_values = reconcile_gate_parameters(gate.model_recipe,model.parameters,gate.terms,extra,Dict(),missing_sites)
    require_resolved_inputs((;missing=missing_sites))
    resolved = Dict{Num,Number}(resolved_values)
    return extra,resolved
end

"""
    make_hamiltonian(model::NumericalModel, gate::GateRecipe; device=nothing, scalar=1, remove_vacuum=false, herm_check=1e-9)

Compile a gate against a compatible captured model using only cached complete
operator products. No model is built. Concrete recipe trees must agree in basis
choices and effective explicit reference assignments. Omitted assignments inherit
`model.parameters`. An omitted leaf dimension inherits the captured construction
dimension. An explicit dimension must match. With `device`, omitted dimensions
are captured from the current device before comparison. A six-state construction
projected onto two states still requires construction dimension six.
Historical captures without a recorded dimension cannot establish compatibility
with an explicit requested dimension. Controls may replace
reference values at runtime.
Missing products require an explicit rebuild with the gate terms. `scalar` and
fixed coefficient factors are folded into fresh matrices before `herm_check`,
with the same units and cleanup semantics as `make_hamiltonian(model)`.
Supply `device` to resolve registered model names, including gates registered
with `add_gate!`: `make_hamiltonian(model, gate; device=device)`.
"""
function make_hamiltonian(model::NumericalModel,gate::GateRecipe;device=nothing,free_parameters=(),scalar::Number=1,remove_vacuum::Bool=false,herm_check=1e-9)
    if !isnothing(device)
        components = Dict{Symbol,Component}()
        gate = capture_gate(device,gate;components)
        if _has_derivation(model.recipe)
            known = union(Set(keys(model.parameters)),Set{Num}(v for term in gate.terms for v in values(term.variables)))
            _check_reuse_recipe(gate.model_recipe,model.recipe,Dict{Num,Number}(),known)
            _check_reuse_derivation_sources(gate.model_recipe,model.recipe,components)
        end
    end
    extra,values = _reuse_gate_data(model,gate)
    return _compile_gate(model,gate,extra,values;free_parameters,scalar,remove_vacuum,herm_check)
end
