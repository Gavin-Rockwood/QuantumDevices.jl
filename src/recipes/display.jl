# Declared values remain available through .parameters; display lists their names.
function declared_override_details(parameters; heading = "declared overrides:")
    isempty(parameters) && return [heading * " none"]
    return vcat([heading], ["  • " * string(name) for (name, _) in ordered_parameters(parameters)])
end

function recipe_detail_row!(lines, prefix, detail, width)
    if startswith(detail, "  • ")
        # Parameter names can be long single tokens; keep continuation rows aligned.
        row_prefix = prefix * "  • "
        available = max(1, width - textwidth(row_prefix))
        row = ""
        for character in chop(detail; head = 4, tail = 0)
            if !isempty(row) && textwidth(row) + textwidth(character) > available
                push!(lines, row_prefix * row)
                row_prefix = prefix * "    "
                row = ""
            end
            row *= character
        end
        isempty(row) || push!(lines, row_prefix * row)
    else
        graph_row!(lines, prefix, detail, width)
    end
    return nothing
end

# Recipe summaries and planned-build displays share the graph renderer.
function Base.show(io::IO, recipe::Leaf)
    return print(
        io,
        "Leaf(",
        recipe.component,
        ", dimension=",
        recipe.dimension,
        ", parameters=",
        sort!(string.(collect(keys(recipe.overrides)))),
        ", generator overrides=",
        length(recipe.generators),
        ", control maps=", collect(keys(recipe.control_maps)),
        ")",
    )
end

function Base.show(io::IO, recipe::ResolvedRecipe)
    print(io, "ResolvedRecipe(")
    show(io, recipe.definition)
    return print(
        io,
        ", resolved parameters=",
        recipe.parameters,
        ", inputs=",
        first.(recipe.inputs),
        ")",
    )
end

function Base.show(io::IO, recipe::Combine)
    return print(
        io,
        "Combine(inputs=",
        recipe.inputs,
        ", interactions=",
        recipe.interactions,
        ", parameters=",
        sort!(string.(collect(keys(recipe.overrides)))),
        ", control maps=", collect(keys(recipe.control_maps)),
        ")",
    )
end

Base.show(io::IO, recipe::CompositeRecipe) = print(
    io,
    "Recipe(components=",
    recipe.components,
    ", inputs=",
    keys(recipe.inputs),
    ", states=",
    Dict(alias => state_description(states) for (alias, states) in recipe.states),
    ", local interactions=",
    [i.name for i in recipe.interactions],
    ", max_dimension=",
    recipe.max_dimension,
    ", control maps=", collect(keys(recipe.control_maps)),
    isempty(recipe.free) ? "" : ", free=" * string(recipe.free),
    isempty(recipe.at) ? "" : ", at=" * string(recipe.at),
    isnothing(recipe.procedure) ? "" : ", procedure=" * string(recipe.procedure.mode),
    ")",
)

# Coverage summaries use declarations without resolving or generating matrices.
function coverage_description(recipe)
    recipe isa Leaf && return string(recipe.component)
    recipe isa CompositeRecipe && return join(recipe.components, ", ")
    return "unknown (named upstream inputs)"
end

# Axis coverage stays compact even for sparse retained labels.
function label_axis_description(levels)
    contiguous = last(levels) - first(levels) + 1 == length(levels)
    if !contiguous && length(levels) > 8
        return "$(first(levels)):$(last(levels)) ($(length(levels)) selected levels; gaps)"
    end
    return state_description(levels)
end

# Distinguish Cartesian label products from sparse axis coverage.
function state_description(states)
    isnothing(states) && return "all"
    isempty(states) && return "[]"
    if first(states) isa Tuple
        axes = [sort!(unique(label[index] for label in states)) for index in eachindex(first(states))]
        complete = prod(big(length(axis)) for axis in axes) == length(states)
        ranges = join((string(index, "=", label_axis_description(axis)) for (index, axis) in enumerate(axes)), "; ")
        return "$(length(states)) occupation labels · " *
            (complete ? "Cartesian product" : "sparse selection; axis coverage only") * " · axes " * ranges
    end
    length(states) > 1 &&
        all(i -> states[i] == states[1] + i - 1, eachindex(states)) &&
        return string(first(states), ":", last(states))
    return "[" * join(states, ", ") * "]"
end

# Default recipe inspection delegates to the graph traversal and renderer.
function Base.show(io::IO, ::MIME"text/plain", recipe::Recipe)
    if !(recipe isa Leaf)
        get(io, :compact, false) && return show(io, recipe)
        view = graph(recipe)
        lines = String[]
        width = displaysize(io)[2]
        graph_row!(lines, "", (recipe isa Combine ? "Combine (compatibility)" : "Recipe") *
                   " · components: " * coverage_description(recipe), width)
        graph_row!(lines, "  ", "control maps: " * list_summary(io,keys(recipe.control_maps)), width)
        graph_row!(lines, "", "Planned build (branches are upstream inputs)", width)
        push!(lines, "")
        graph_node_rows!(lines, view.root, "", width; root = true)
        graph_lines!(lines, view.root, "", width)
        return print(io, join(lines, "\n"))
    end
    lines = [
        (recipe isa Leaf ? "Leaf" : recipe isa Combine ? "Combine (compatibility)" : "Recipe") *
        " · components: " *
        coverage_description(recipe),
    ]
    if recipe isa Leaf
        push!(
            lines,
            "  initial dimension: " *
            (isnothing(recipe.dimension) ? "default" : string(recipe.dimension)),
        )
        push!(
            lines,
            "  generator overrides: " * list_summary(io, [r.name for r in keys(recipe.generators)]),
        )
    end
    push!(lines, "  control maps: " * list_summary(io,keys(recipe.control_maps)))
    for detail in declared_override_details(recipe.overrides; heading = "declared parameter overrides:")
        recipe_detail_row!(lines, "  ", detail, displaysize(io)[2])
    end
    return summary_lines(io, recipe, lines)
end

# Resolved provenance summarizes captured values separately from declared overrides.
function Base.show(io::IO, ::MIME"text/plain", recipe::ResolvedRecipe)
    return summary_lines(
        io,
        recipe,
        [
            "ResolvedRecipe · components: " * coverage_description(recipe.definition),
            "  resolved build values: " * parameter_values(recipe.parameters),
            "  immediate input aliases: " * list_summary(io, first.(recipe.inputs); ordered = true),
            "  inspect .definition for declared overrides or graph(recipe) for upstream inputs",
        ],
    )
end


Base.show(io::IO, binding::InputBinding) =
    print(io, "InputBinding(", binding.name, ", owners=", binding.owners, ")")
Base.show(io::IO, operators::InputOperators) =
    print(io, "InputOperators(", getfield(operators, :binding).name, ", names=", propertynames(operators), ")")

