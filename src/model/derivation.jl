# Symbolic stages share one traversal between public inspection and build preparation.
recipe_procedure(definition) = definition isa CompositeRecipe ? definition.procedure : nothing

function derive_node(definition, children, components; path="target", systems=nothing)
    if definition isa Leaf
        H = components[definition.component].hamiltonian
        return (;input=H, output=H, history=nothing, expanded=H)
    end
    interactions = physical_expression.([term.expression for term in definition.interactions])
    H = foldl(+, interactions; init=foldl(+, (child.expanded for child in children)))
    spec = recipe_procedure(definition)
    isnothing(spec) && return (;input=H, output=H, history=nothing, expanded=H)
    systems = isnothing(systems) ? procedure_systems(spec, components, recipe_owners(nothing, definition)) : systems
    return run_procedure(spec, H, systems; path)
end

"""
    derive(device, recipe)

Apply captured symbolic procedures bottom up, without generating matrices.
Return `input`, named `output`, fresh `history`, executable `expanded`, and
ordered upstream `inputs`. Analysis-only stages are available for inspection.
"""
function derive(device::QuantumDevice, recipe::Union{Recipe,Symbol})
    components = Dict{Symbol,Component}()
    definition = snapshot_recipe(device, recipe; components)
    function visit(source, path)
        declarations = recipe_inputs(source)
        visited = [visit(input.recipe, "$path -> $(input.name)") for input in declarations]
        inputs = [input.name => child.result for (input,child) in zip(declarations,visited)]
        dimension = if source isa Leaf
            isnothing(source.dimension) ? components[source.component].dimension : source.dimension
        else
            dimensions = Any[]
            for (input,child) in zip(declarations,visited)
                request = input.states
                if !isnothing(request) && !(first(request) isa Tuple) && !isnothing(child.dimension)
                    all(i -> i < child.dimension,request) || throw(ArgumentError(
                        "$path -> $(input.name): retained state out of bounds for input dimension $(child.dimension)"))
                end
                push!(dimensions,isnothing(request) ? child.dimension : length(request))
            end
            any(isnothing,dimensions) ? nothing : prod(big.(dimensions))
        end
        result = derive_node(source, last.(inputs), components; path)
        return (;result=(;result..., inputs), dimension)
    end
    return visit(definition, "target").result
end

# Numerical stages may only use declared operators and physical scalar inputs.
function validate_derived_hamiltonian(result, owners, variables, operators; path="target")
    expression = result.expanded
    expression isa DeviceExpr || throw(ArgumentError("$path: procedure output must be a native operator expression"))
    issubset(expression_owners(expression), Set(owners)) ||
        throw(ArgumentError("$path: procedure introduced an undeclared operator space"))
    all(ref -> ref isa OperatorRef && ref in operators, refs(expression, :op)) ||
        throw(ArgumentError("$path: procedure introduced an undeclared operator or changed representation; use mode=:analysis"))
    inputs = Set(Symbolics.wrap(variable) for variable in refs(expression, :param))
    all(is_parameter, inputs) && issubset(inputs, Set(variables)) ||
        throw(ArgumentError("$path: procedure output contains unresolved shorthand or undeclared physical inputs"))
    return expression
end

"""
    replay_derivation(model; path=())

Explicitly rerun one captured procedure against its saved symbolic input and
algebra declarations. Return the fresh result and structural/environment
comparison without changing the model. `path` selects upstream input aliases.
"""
function replay_derivation(model::NumericalModel; path=())
    path isa Tuple && all(x -> x isa Symbol, path) ||
        throw(ArgumentError("path must be a tuple of recipe input aliases"))
    captured = model.recipe
    for alias in path
        index = findfirst(input -> first(input) === alias, captured.inputs)
        isnothing(index) && throw(ArgumentError("unknown derivation input path $path"))
        captured = last(captured.inputs[index])
    end
    isnothing(captured.derivation) && throw(ArgumentError("no procedure derivation recorded at path $path"))
    spec = recipe_procedure(captured.definition)
    isnothing(spec) && throw(ArgumentError("recorded derivation has no procedure declaration"))
    return replay_record(captured.derivation, spec; path=isempty(path) ? "target" : join(string.(path), " -> "))
end
