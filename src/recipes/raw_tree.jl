# Static inspection retains syntax rather than invoking the recipe's closures.
struct RawRecipeTreeStage
    row::RecipeTreeRow
    roles::Set{Symbol}
end

function raw_recipe_code(value)
    syntax = value isa Expr ? Base.remove_linenums!(deepcopy(value)) : value
    return join(split(sprint(io -> Base.show_unquoted(io,syntax)))," ")
end

function raw_recipe_roles(value, roles, stages)
    value isa Symbol && return haskey(stages,value) ? stages[value].roles :
        value in roles ? Set([value]) : Set{Symbol}()
    value isa Expr || return Set{Symbol}()
    value.head === :quote && return Set{Symbol}()
    return union(Set{Symbol}(),(raw_recipe_roles(argument,roles,stages) for argument in value.args)...)
end

function raw_recipe_references(value, roles, stages, references=Symbol[])
    if value isa Symbol
        (value in roles || haskey(stages,value)) && !(value in references) && push!(references,value)
    elseif value isa Expr && value.head !== :quote
        foreach(argument -> raw_recipe_references(argument,roles,stages,references),value.args)
    end
    return references
end

function raw_recipe_input(role, bindings)
    text = "input $role"
    if !isnothing(bindings) && haskey(bindings,role)
        value = bindings[role]
        name = value isa Component ? value.name : value
        text *= "=" * repr(name)
    end
    return RawRecipeTreeStage(RecipeTreeRow(text),Set([role]))
end

function raw_recipe_options(call)
    options = Any[]
    positional = Any[]
    for argument in call.args[2:end]
        if Meta.isexpr(argument,:parameters)
            append!(options,argument.args)
        elseif Meta.isexpr(argument,:kw)
            push!(options,argument)
        else
            push!(positional,argument)
        end
    end
    return positional,options
end

function raw_recipe_option_text(option)
    Meta.isexpr(option,:kw,2) || Meta.isexpr(option,:(=),2) || return raw_recipe_code(option)
    return string(first(option.args),"=",raw_recipe_code(last(option.args)))
end

function raw_recipe_stage(value, roles, stages, free, bindings; alias=nothing)
    if value isa Symbol && haskey(stages,value)
        stage = stages[value]
        isnothing(alias) && return stage
        return RawRecipeTreeStage(RecipeTreeRow("$alias",[stage.row]),stage.roles)
    elseif value isa Symbol && value in roles
        stage = raw_recipe_input(value,bindings)
        isnothing(alias) && return stage
        return RawRecipeTreeStage(RecipeTreeRow("$alias",[stage.row]),stage.roles)
    end
    prefix = isnothing(alias) ? "" : "$alias: "
    if Meta.isexpr(value,:call) && first(value.args) in RECIPE_OPERATION_NAMES
        operation = first(value.args)
        arguments,options = raw_recipe_options(value)
        sources = operation === :combine ? arguments : arguments[1:min(1,length(arguments))]
        source_values = Any[]
        for source in sources
            Meta.isexpr(source,:tuple) ? append!(source_values,source.args) : push!(source_values,source)
        end
        children = [raw_recipe_stage(source,roles,stages,free,bindings).row for source in source_values]
        owners = union(Set{Symbol}(),(raw_recipe_roles(source,roles,stages) for source in source_values)...)
        details = String[]
        if operation === :retain
            push!(details,"states=" * join(raw_recipe_code.(arguments[2:end]),", "))
        elseif operation === :symbolic && length(arguments) > 1
            push!(details,"procedure=" * raw_recipe_code(arguments[2]))
        end
        append!(details,raw_recipe_option_text.(options))
        if operation === :retain
            append!(details,["@free " * directive.text for directive in free if
                !isempty(directive.roles) && !isdisjoint(owners,directive.roles)])
        end
        text = prefix * string(operation)
        isempty(details) || (text *= " | " * join(details," | "))
        return RawRecipeTreeStage(RecipeTreeRow(text,children),owners)
    end
    owners = raw_recipe_roles(value,roles,stages)
    children = [haskey(stages,name) ? stages[name].row : raw_recipe_input(name,bindings).row
        for name in raw_recipe_references(value,roles,stages)]
    return RawRecipeTreeStage(RecipeTreeRow(prefix * raw_recipe_code(value),children),owners)
end

# Split tuple retain into its independent source/selection branches before naming.
function raw_recipe_assignment!(stages, lhs, rhs, roles, free, bindings)
    if Meta.isexpr(lhs,:tuple)
        names = lhs.args
        if Meta.isexpr(rhs,:call) && first(rhs.args) === :retain
            arguments,options = raw_recipe_options(rhs)
            if !isempty(arguments) && Meta.isexpr(first(arguments),:tuple) &&
                    length(first(arguments).args) == length(names) == length(arguments) - 1
                for (name,source,selection) in zip(names,first(arguments).args,arguments[2:end])
                    call = Expr(:call,:retain,Expr(:parameters,options...),source,selection)
                    stages[name] = raw_recipe_stage(call,roles,stages,free,bindings;alias=name)
                end
                return
            end
        end
        for name in names
            stages[name] = raw_recipe_stage(rhs,roles,stages,free,bindings;alias=name)
        end
    else
        stages[lhs] = raw_recipe_stage(rhs,roles,stages,free,bindings;alias=lhs)
    end
    return
end

function raw_recipe_tree(recipe::RawRecipe, bindings=nothing; notes=String[])
    roles = recipe.inputs
    stages = Dict{Symbol,RawRecipeTreeStage}()
    free = NamedTuple{(:text,:roles),Tuple{String,Set{Symbol}}}[]
    current = nothing
    for entry in recipe.body.args
        entry isa LineNumberNode && continue
        if Meta.isexpr(entry,:(=),2)
            lhs,rhs = entry.args
            raw_recipe_assignment!(stages,lhs,rhs,roles,free,bindings)
            operation = Meta.isexpr(rhs,:call) && first(rhs.args) in RECIPE_OPERATION_NAMES
            if !operation
                push!(notes,"Local: " * raw_recipe_code(lhs) * " = " * raw_recipe_code(rhs))
            end
        elseif Meta.isexpr(entry,:macrocall) && first(entry.args) === Symbol("@free")
            for reference in entry.args[3:end]
                variable = Meta.isexpr(reference,:call,3) && first(reference.args) === :(=>) ? reference.args[2] : reference
                owners = raw_recipe_roles(variable,roles,stages)
                text = raw_recipe_code(reference)
                push!(free,(;text,roles=owners))
                isempty(owners) && push!(notes,"@free " * text * " (pending input resolution)")
            end
        elseif Meta.isexpr(entry,:macrocall) && first(entry.args) === Symbol("@step")
            kind,positional,keywords = recipe_step_parts(entry)
            source = isnothing(current) ? (length(roles) == 1 ? only(roles) : Expr(:tuple,roles...)) : current
            arguments = kind === :combine ? Any[roles...] : Any[source,positional...]
            call = Expr(:call,kind,Expr(:parameters,(Expr(:kw,key,value) for (key,value) in keywords)...),arguments...)
            stage = raw_recipe_stage(call,roles,stages,free,bindings)
            current = gensym(:stage)
            stages[current] = stage
        elseif Meta.isexpr(entry,:return,1)
            value = only(entry.args)
            alias = Meta.isexpr(value,:call) ? :target : nothing
            return raw_recipe_stage(value,roles,stages,free,bindings;alias).row
        end
    end
    return isnothing(current) ? RecipeTreeRow("inputs",[raw_recipe_input(role,bindings).row for role in roles]) : stages[current].row
end

function Base.show(io::IO, ::MIME"text/plain", recipe::RawRecipe)
    get(io,:compact,false) && return show(io,recipe)
    header = "RawRecipe(" * (isnothing(recipe.name) ? "anonymous" : string(recipe.name)) * ")"
    details = ["Inputs: " * join(string.(recipe.inputs),", ")]
    if !isempty(recipe.keywords)
        keywords = [string(name) * (haskey(recipe.keyword_defaults,name) ?
            " = " * raw_recipe_code(recipe.keyword_defaults[name]) : " (required)") for name in recipe.keywords]
        push!(details,"Keywords: " * join(keywords,", "))
    end
    notes = String[]
    root = raw_recipe_tree(recipe;notes)
    append!(details,notes)
    return show_recipe_tree(io,header,details,root)
end
