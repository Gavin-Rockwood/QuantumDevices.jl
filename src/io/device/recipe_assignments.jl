# Historical provenance may lack assignments; a partial cache is never complete.
function _validate_recipe_assignments(definition, hamiltonian, operators, products, path)
    present = (!isnothing(hamiltonian),!isnothing(operators),!isnothing(products))
    any(present) || return nothing
    all(present) || _ioerror(path,"incomplete stored recipe assignments")
    hamiltonian isa DeviceExpr && operators isa AbstractDict && products isa AbstractDict ||
        _ioerror(path,"invalid stored recipe assignment types")
    owners = Set(collect_input_declarations(nothing,definition).owners)
    issubset(expression_owners(hamiltonian),owners) || _ioerror(path,"stored Hamiltonian has an unknown owner")
    all(ref -> ref isa OperatorRef && haskey(operators,ref),refs(hamiltonian,:op)) ||
        _ioerror(path,"stored Hamiltonian references an unassigned physical operator")
    all(ref -> ref isa OperatorRef && ref.owner in owners,keys(operators)) ||
        _ioerror(path,"stored operator assignment has an invalid physical owner")
    for word in keys(products)
        word isa Tuple && all(factor -> factor isa Tuple && length(factor) == 2 &&
            factor[1] isa OperatorRef && factor[2] isa Bool && haskey(operators,factor[1]),word) ||
            _ioerror(path,"stored complete-product assignment has an invalid ordered word")
    end
    required = try
        physical_terms(hamiltonian)
    catch error
        error isa InterruptException && rethrow()
        _ioerror(path,"stored Hamiltonian cannot be lowered to complete products: $(sprint(showerror,error))")
    end
    all(term -> haskey(products,first(term)),required) ||
        _ioerror(path,"stored recipe is missing a complete operator product required by its Hamiltonian")
    dimensions = nothing
    for operator in Iterators.flatten((values(operators),values(products)))
        operator isa QuantumObject && QuantumToolbox.isoper(operator) &&
            size(operator,1) == size(operator,2) && operator.dimensions.to == operator.dimensions.from ||
            _ioerror(path,"stored recipe assignment must be a square quantum operator")
        if isnothing(dimensions)
            dimensions = operator.dimensions
        else
            operator.dimensions == dimensions || _ioerror(path,"stored recipe assignments use different bases")
        end
    end
    return nothing
end

function _assignment_maps_equal(left, right)
    Set(keys(left)) == Set(keys(right)) || return false
    return all(keys(left)) do key
        a,b = left[key],right[key]
        a.dimensions == b.dimensions && typeof(a.type) === typeof(b.type) && isequal(a.data,b.data)
    end
end

function _restore_model_assignments(fields, path)
    fields.H isa QuantumObject && fields.eigensystem isa DressedStates &&
        fields.owners isa AbstractSet && all(owner -> owner isa Symbol,fields.owners) ||
        _ioerror(path,"invalid numerical model fields")
    recipe = fields.recipe
    recipe isa ResolvedRecipe || _ioerror(path,"stored numerical model requires resolved recipe provenance")
    legacy = haskey(fields,:hamiltonian)
    if legacy
        _validate_recipe_assignments(recipe.definition,fields.hamiltonian,fields.operators,fields.operator_products,path)
        if isnothing(recipe.hamiltonian)
            model = NumericalModel(recipe,fields.H,fields.eigensystem,
                Dict{OperatorRef,QuantumObject}(fields.operators),fields.hamiltonian,
                Set{Symbol}(fields.owners),Dict{Tuple,QuantumObject}(fields.operator_products))
        else
            isequal(recipe.hamiltonian,fields.hamiltonian) &&
                _assignment_maps_equal(recipe.operators,fields.operators) &&
                _assignment_maps_equal(recipe.operator_products,fields.operator_products) ||
                _ioerror(path,"conflicting recipe and legacy model assignments")
            model = NumericalModel(recipe,fields.H,fields.eigensystem,Set{Symbol}(fields.owners))
        end
    else
        isnothing(recipe.hamiltonian) && _ioerror(path,"numerical model is missing its recipe assignments")
        _validate_recipe_assignments(recipe.definition,recipe.hamiltonian,recipe.operators,recipe.operator_products,path)
        model = NumericalModel(recipe,fields.H,fields.eigensystem,Set{Symbol}(fields.owners))
    end
    return _validate_stored_model(model,path)
end
