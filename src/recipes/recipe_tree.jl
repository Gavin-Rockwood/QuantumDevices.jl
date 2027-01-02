# Shared text-only tree layout for declarations, prepared recipes and baked frames.
struct RecipeTreeRow
    text::String
    children::Vector{RecipeTreeRow}
end
RecipeTreeRow(text::String) = RecipeTreeRow(text,RecipeTreeRow[])

# Wrap long symbolic names as well as ordinary words, without repeating a tree
# connector on continuation rows.
function recipe_tree_row!(lines, prefix, text, width; continuation=prefix)
    row = ""
    for word in split(text)
        if !isempty(row) && textwidth(prefix * row * " " * word) > width
            push!(lines, prefix * row)
            prefix, row = continuation, ""
        end
        !isempty(row) && (row *= " ")
        for character in word
            if !isempty(row) && textwidth(prefix * row) + textwidth(character) > width
                push!(lines, prefix * row)
                prefix, row = continuation, ""
            end
            row *= character
        end
    end
    isempty(row) || push!(lines, prefix * row)
    return nothing
end

function recipe_tree_rows!(lines, node, prefix, width; connector="", continuation=prefix)
    recipe_tree_row!(lines,prefix * connector,node.text,width;continuation)
    for (index,child) in enumerate(node.children)
        lastchild = index == length(node.children)
        recipe_tree_rows!(lines,child,continuation,width;
            connector=lastchild ? "└── " : "├── ",
            continuation=continuation * (lastchild ? "    " : "│   "))
    end
    return nothing
end

function show_recipe_tree(io, header::String, details::Vector{String}, root::RecipeTreeRow)
    lines = String[]
    width = displaysize(io)[2]
    recipe_tree_row!(lines,"",header,width)
    for detail in details
        recipe_tree_row!(lines,"",detail,width)
    end
    push!(lines,"")
    recipe_tree_rows!(lines,root,"",width)
    return print(io,join(lines,"\n"))
end

# Keep complete occupation products recognizable as independent per-mode ranges.
function recipe_tree_states(states)
    if !isnothing(states) && !isempty(states) && first(states) isa Tuple
        axes = [sort!(unique(label[index] for label in states)) for index in eachindex(first(states))]
        complete = prod(big(length(axis)) for axis in axes) == length(states)
        if complete && all(axis -> last(axis)-first(axis)+1 == length(axis),axes)
            return join((string(first(axis),":",last(axis)) for axis in axes),", ") * " (joint)"
        end
    end
    return state_description(states)
end

function prepared_tree_variables(source)
    source = recipe_declaration_source(source)
    source isa Component && return Set{Num}(values(source.variables))
    source isa Recipe && return recipe_input_variables(source,Dict())
    variables = Set{Num}()
    source isa RecipeDeclaration || return variables
    for child in source.sources
        union!(variables,prepared_tree_variables(child))
    end
    interactions = get(source.options,:interactions,())
    if interactions isa Union{AbstractVector,Tuple}
        for interaction in interactions
            interaction isa Interaction && union!(variables,values(interaction.variables))
        end
    end
    return variables
end

function prepared_tree_pending(source)
    source = recipe_declaration_source(source)
    source isa Symbol && return true
    source isa RecipeDeclaration || return false
    interactions = get(source.options,:interactions,())
    pending = interactions === :auto ||
        (interactions isa Union{Tuple,AbstractVector} && any(term -> term isa Symbol,interactions))
    return pending || any(prepared_tree_pending,source.sources)
end

function prepared_recipe_tree(source; alias="target", inherited=())
    source = recipe_declaration_source(source)
    if source isa Component
        name = string(source.name)
        label = alias == name ? name : "$alias · $name"
        return RecipeTreeRow(label * " ($(source.dimension))")
    elseif source isa Recipe
        return RecipeTreeRow("$alias · captured $(nameof(typeof(source))) · components: " * coverage_description(source))
    elseif !(source isa RecipeDeclaration)
        return RecipeTreeRow("$alias · $source")
    end
    operation,options = source.operation,source.options
    if operation === :free
        return prepared_recipe_tree(only(source.sources);alias,inherited)
    elseif operation === :nested
        return prepared_recipe_tree(only(source.sources);alias,inherited=(inherited...,options.directives...))
    end
    label = "$alias: $operation"
    if operation === :retain
        label *= " | states=" * recipe_tree_states(options.selection)
        known = prepared_tree_variables(only(source.sources))
        active = (get(options,:_free_directives,())...,inherited...)
        free = Set{Num}(variable for variable in get(options,:free,()) if variable in known)
        union!(free,(first(pair) for pair in active if first(pair) in known))
        references = Dict{Num,Number}(get(options,:at,()))
        for (variable,value) in active
            variable in known && !isnothing(value) && (references[variable] = value)
        end
        if !isempty(free)
            names = [haskey(references,v) ? "$v => $(references[v])" : string(v) for v in sort!(collect(free);by=string)]
            label *= " | @free " * join(names,", ")
        end
        if prepared_tree_pending(only(source.sources))
            pending = Set{Num}(get(options,:free,()))
            union!(pending,first.(active))
            setdiff!(pending,known)
            isempty(pending) || (label *= " | @free " * join(sort!(string.(collect(pending))),", ") * " (pending device)")
        end
    elseif operation === :numerical
        isnothing(options.dimensions) || (label *= " · dimensions: " * join(options.dimensions," × "))
    elseif operation === :symbolic
        label *= " · systems: " * join(options.procedure.systems,", ")
    end
    for (key,value) in pairs(options)
        key in (:selection,:_free_directives,:free,:at,:dimensions,:procedure) && continue
        if key === :interactions
            label *= value === :auto ? " · interactions: auto (pending device)" :
                " · interactions: " * join((string(term isa Interaction ? term.name : term) for term in value),", ")
        else
            label *= " · $key: $value"
        end
    end
    children = RecipeTreeRow[]
    for child in source.sources
        unwrapped = recipe_declaration_source(child)
        child_alias = unwrapped isa RecipeDeclaration ? string(unwrapped.alias) :
            unwrapped isa Component ? string(unwrapped.name) : "input"
        push!(children,prepared_recipe_tree(child;alias=child_alias,inherited))
    end
    return RecipeTreeRow(label,children)
end

function Base.show(io::IO, ::MIME"text/plain", prepared::PreparedRecipe)
    get(io,:compact,false) && return show(io,prepared)
    name = isnothing(prepared.recipe) || isnothing(prepared.recipe.name) ? "anonymous" : string(prepared.recipe.name)
    bindings = join((string(role," = ",value isa Component ? value.name : value) for (role,value) in pairs(prepared.inputs)),", ")
    details = ["Inputs: " * bindings]
    isempty(prepared.arguments) || push!(details,"Arguments: " * join((string(key," = ",value) for (key,value) in pairs(prepared.arguments)),", "))
    root = prepared.definition isa DeferredRecipe ? raw_recipe_tree(prepared.recipe,prepared.inputs) : prepared_recipe_tree(prepared.definition)
    return show_recipe_tree(io,"PreparedRecipe · " * name,details,root)
end
