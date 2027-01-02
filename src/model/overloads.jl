function Base.getproperty(model::NumericalModel, name::Symbol)
    if name in (:hamiltonian,:operators,:operator_products)
        return getfield(getfield(model,:recipe),name)
    elseif name == :control_maps
        return getfield(model,:recipe).definition.control_maps
    elseif name == :parameters
        return getfield(getfield(model,:recipe),:parameters)
    elseif name == :variables
        return recipe_variables(getfield(model,:recipe))
    elseif name == :states
        return getfield(model, :eigensystem).states
    elseif name in (:energies, :spectrum)
        return getfield(model, :eigensystem).energies
    elseif name == :labeling
        tracking = getfield(model, :eigensystem).tracking
        return tracking.tracked ? tracking : nothing
    end
    return getfield(model, name)
end

Base.propertynames(model::NumericalModel, private::Bool = false) =
    (fieldnames(typeof(model))..., :parameters, :variables, :states, :energies, :spectrum, :labeling, :control_maps, :hamiltonian, :operators, :operator_products)
"""Return energy-ordered eigenstates in the model construction basis."""
states(model::NumericalModel) =
    collect(model.states)

function Base.show(io::IO, model::NumericalModel)
    return print(
        io,
        "NumericalModel(owners=",
        sort!(collect(model.owners)),
        ", dimension=",
        length(model.spectrum),
        ", operators=",
        length(model.operators),
        ")",
    )
end

"""Zero-based energy index for a complete occupation tuple in model component order."""
stateindex(model::NumericalModel, key::Tuple) = tracking_row(model.eigensystem.tracking, key) - 1
stateindex(model::NumericalModel, first::Int, rest::Int...) = stateindex(model, (first, rest...))
"""Return the labeled eigenstate in model construction coordinates, as `model.states(key)`."""
state(model::NumericalModel, key::Tuple) = model.states(key)
state(model::NumericalModel, first::Int, rest::Int...) = state(model, (first, rest...))

function phase_counts(tracking::TrackingResult)
    tracking.tracked || return nothing
    accuracy = getfield(tracking, :_accuracy)
    hasproperty(accuracy, :phases) || return nothing
    rows = accuracy.phases
    counts = map((:baking, :evaluation)) do phase
        present = any(row -> !isnothing(getproperty(row, phase)), rows)
        present || return nothing
        return count(rows) do row
            diagnostic = getproperty(row, phase)
            return !isnothing(diagnostic) && diagnostic.ambiguous
        end
    end
    return (; baking=counts[1], evaluation=counts[2])
end

function Base.show(io::IO, ::MIME"text/plain", model::NumericalModel)
    previewcount = min(length(model.spectrum), 6)
    preview =
        join(model.spectrum[1:previewcount], ", ") *
        (previewcount < length(model.spectrum) ? " … ($(length(model.spectrum)) total)" : "")
    labeling =
        isnothing(model.labeling) ? "unavailable" :
        "$(length(model.eigensystem.keys)) labels, $(count(d->d.ambiguous,model.labeling.diagnostics)) ambiguous, $(count(d->d.low_overlap,model.labeling.diagnostics)) low-overlap"
    lines = [
        "NumericalModel · dimension $(length(model.spectrum))",
        "  owners: " * list_summary(io, model.owners),
        "  spectrum (E/h): " * preview,
        "  operators ($(length(model.operators))): " * list_summary(io, keys(model.operators)),
        "  labeling: " * labeling,
        "  provenance: $(nameof(typeof(model.recipe.definition))) · resolved recipe with $(length(model.recipe.inputs)) immediate inputs",
    ]
    phases = phase_counts(model.eigensystem.tracking)
    if !isnothing(phases)
        baking = isnothing(phases.baking) ? "absent" : string(phases.baking)
        evaluation = isnothing(phases.evaluation) ? "absent" : string(phases.evaluation)
        insert!(lines, length(lines),
            "  ambiguity by phase · baking $baking · evaluation $evaluation (counts may overlap)")
    end
    return summary_lines(io, model, lines)
end

function model_identity(model::NumericalModel)
    n = length(model.spectrum)
    dimensions = Tuple(model.H.dims[1])
    return qeye(n; dims=dimensions)
end

"""Retrieve the model's physical symbolic Hamiltonian; numerical reference data remains in `.H`."""
get_hamiltonian(model::NumericalModel) = get_hamiltonian(getfield(model,:recipe))
function get_hamiltonian(recipe::ResolvedRecipe)
    isnothing(recipe.hamiltonian) && throw(ArgumentError("this provenance-only recipe has no captured Hamiltonian assignments"))
    return recipe.hamiltonian
end

function Base.show(io::IO, baked::BakedRecipe)
    print(io, "BakedRecipe(components=[", join(baked.branch.node.owners, ", "),
        "], dimension=", baked.branch.node.dimension, ", free=[",
        join(sort!(string.(collect(baked.free))), ", "), "])")
    return nothing
end

Base.summary(io::IO, baked::BakedRecipe) = show(io, baked)

# Projection references belong to the captured input models, which can differ
# from the evaluated defaults when a stage supplies explicit `at` values.
function baked_projection_description(branch, free)
    node = branch.node
    local_free = projection_free(node.definition)
    selected = [child for (child,selection) in zip(branch.children,node.selections) if !isnothing(selection)]
    affected = Set{Num}()
    for child in selected
        union!(affected, intersect(free, child.node.relevant))
    end
    description = ""
    if !isempty(local_free)
        reference = only(branch.frame.models).parameters
        values = Dict(variable=>reference[variable] for variable in intersect(affected,local_free))
        isempty(values) || (description = " · fixed: " * parameter_values(values))
    end
    adaptive = setdiff(affected, local_free)
    isempty(adaptive) || (description *= " · adaptive: " * join(sort!(string.(collect(adaptive))), ", "))
    return description, !isempty(adaptive)
end

function baked_recipe_tree(branch, free, aliases=Dict{Tuple,Symbol}(); alias="target", path=())
    node = branch.node
    if node.definition isa Leaf
        description = alias == string(node.definition.component) ? alias : "$alias · $(node.definition.component)"
        description *= " ($(node.dimension)) [baked]"
    else
        operation = recipe_stage_operation(node.definition, [child.node.definition for child in branch.children])
        unary_selection = length(branch.children) == 1 && !isnothing(only(node.selections))
        action = operation === :derive ? "derive" : unary_selection ? "retain" : "combine"
        unary_selection && (action *= " " * recipe_tree_states(only(node.selections)))
        dimensions = join((string(child.node.dimension) for child in branch.children), " × ")
        description = "$alias · $action ($dimensions → $(node.dimension))"
        projection, adaptive = baked_projection_description(branch, free)
        description *= projection
        description *= adaptive ? " [adaptive]" : " [baked]"
    end
    children = [baked_recipe_tree(child,free,aliases;
        alias=string(get(aliases,(path...,index),node.aliases[index])),path=(path...,index))
        for (index,child) in enumerate(branch.children)]
    return RecipeTreeRow(description,children)
end

function Base.show(io::IO, ::MIME"text/plain", baked::BakedRecipe)
    get(io, :compact, false) && return show(io, baked)
    header = "BakedRecipe · components: " * list_summary(io,baked.branch.node.owners;ordered=true) *
        " · dimension: $(baked.branch.node.dimension)"
    defaults = Dict(variable=>baked.parameters[variable] for variable in baked.free)
    details = ["Free parameter defaults: " * parameter_values(defaults)]
    return show_recipe_tree(io,header,details,baked_recipe_tree(baked.branch,baked.free,baked.display_aliases))
end
