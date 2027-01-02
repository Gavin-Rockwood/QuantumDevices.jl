# Freeze data while preserving the physical identities used by header roles.
capture_declaration_value(value::UnitRange{<:Integer}) = value
capture_declaration_value(value::Component) = value
capture_declaration_value(value::Interaction) = copy_interaction(value,true)
capture_declaration_value(value::NamedTuple) = map(capture_declaration_value,value)
capture_declaration_value(value::Tuple) = map(capture_declaration_value,value)
function capture_declaration_value(value::AbstractVector)
    items = map(capture_declaration_value,value)
    return RecipeVector{eltype(items)}(items)
end
function capture_declaration_value(value::AbstractDict)
    items = Dict(capture_declaration_value(key)=>capture_declaration_value(item) for (key,item) in value)
    return RecipeMap{keytype(items),valtype(items)}(collect(pairs(items)))
end
capture_declaration_value(value::Pair) = capture_declaration_value(first(value))=>capture_declaration_value(last(value))
capture_declaration_value(value) = freeze_recipe_value(value)

const RECIPE_OPERATION_NAMES = (:retain,:combine,:symbolic,:numerical)

# The directive log is local to one factory invocation. Retains capture its prefix.
recipe_free_context() = Pair{Num,Union{Nothing,Number}}[]

function recipe_free!(context, references...)
    isempty(references) && throw(ArgumentError("@free requires at least one atomic parameter"))
    for reference in references
        variable = reference isa Pair ? first(reference) : reference
        value = reference isa Pair ? last(reference) : nothing
        is_parameter(variable) || throw(ArgumentError("@free requires atomic symbolic parameters"))
        !(reference isa Pair) || physical_value(value) || throw(ArgumentError("@free reference values must be finite concrete real numbers"))
        any(pair -> isequal(first(pair),variable),context) && throw(ArgumentError("duplicate or conflicting @free declaration for $variable"))
        push!(context,variable=>value)
    end
    return nothing
end

function finish_free_declarations(value, context)
    (isnothing(context) || isempty(context)) && return value
    return RecipeDeclaration(:free,(value,),(;directives=Tuple(context)),:free,gensym(:free))
end

function declaration_has_free_projection(recipe, variable)
    recipe isa Leaf && return false
    recipe isa CompositeRecipe && any(other -> isequal(variable,other),recipe.free) && return true
    return any(input -> declaration_has_free_projection(input.recipe,variable),recipe.inputs)
end

capture_free_subrecipe(value, context) = value
capture_free_subrecipe(values::Tuple, context) = map(value -> capture_free_subrecipe(value,context),values)
function capture_free_subrecipe(value::PreparedRecipe, context)
    return RecipeDeclaration(:nested,(value.definition,),(;directives=Tuple(context)),:nested,gensym(:nested))
end

function recipe_operation!(declarations, context::AbstractVector, operation, sources...; kwargs...)
    sources = map(source -> capture_free_subrecipe(source,context),sources)
    if operation === :retain
        return recipe_operation!(declarations,operation,sources...;kwargs...,_free_directives=Tuple(context))
    end
    return recipe_operation!(declarations,operation,sources...;kwargs...)
end

function declaration_projection_options(options, upstream, device, directives, inherited)
    active = (get(options,:_free_directives,())...,inherited...)
    kwargs = Base.structdiff(options,(;selection=nothing,_free_directives=nothing))
    isempty(active) && isempty(directives) && return kwargs
    known = recipe_input_variables(upstream,device.components)
    applicable = filter(pair -> first(pair) in known,active)
    for (variable,_) in directives
        variable in known && !any(pair -> isequal(first(pair),variable),active) &&
            throw(ArgumentError("@free $variable must be declared before an affected retain"))
    end
    isempty(applicable) && return kwargs
    explicit_free,explicit_at = get(kwargs,:free,()),get(kwargs,:at,())
    any(pair -> any(variable -> isequal(first(pair),variable),explicit_free),applicable) &&
        throw(ArgumentError("duplicate or conflicting @free and retain free option"))
    declared_at = Tuple(variable=>value for (variable,value) in applicable if !isnothing(value))
    any(pair -> any(other -> isequal(first(pair),first(other)),explicit_at),declared_at) &&
        throw(ArgumentError("duplicate or conflicting @free and retain at reference"))
    return merge(kwargs,(;free=(Tuple(explicit_free)...,first.(applicable)...),at=(Tuple(explicit_at)...,declared_at...)))
end
recipe_declaration_source(source::PreparedRecipe) = source.definition
recipe_declaration_source(source) = source

function declaration_owners(source)
    source = recipe_declaration_source(source)
    source isa Component && return [source.name]
    source isa Symbol && return [source]
    source isa Recipe && return recipe_owners(nothing,source)
    source isa RecipeDeclaration || throw(ArgumentError("recipe operations require components or recipe declarations"))
    return reduce(vcat,declaration_owners.(source.sources);init=Symbol[])
end

function declaration_is_numerical(source)
    source = recipe_declaration_source(source)
    source isa RecipeDeclaration || return source isa Recipe
    source.operation in (:retain,:numerical) && return true
    return any(declaration_is_numerical,source.sources)
end

function recipe_operation!(declarations, operation, sources...; kwargs...)
    options = (;kwargs...)
    sources = map(recipe_declaration_source,sources)
    isempty(sources) && throw(ArgumentError("$operation requires a source"))
    if operation === :retain
        length(sources) >= 2 || throw(ArgumentError("retain requires a source and a selection"))
        source,selections = first(sources),Base.tail(sources)
        if source isa Tuple
            length(selections) == length(source) || throw(ArgumentError("tuple retain requires one selection per independent input"))
            return map((input,selection) -> recipe_operation!(declarations,:retain,input,selection;kwargs...),source,selections)
        end
        owners = declaration_owners(source)
        selection = if length(selections) == 1
            only(selections)
        else
            length(selections) == length(owners) || throw(ArgumentError("joint retain requires one range per physical component"))
            all(selection -> selection isa Union{AbstractRange,AbstractVector},selections) || throw(ArgumentError("joint retain accepts ordered index vectors or ranges"))
            count = prod(big(length(selection)) for selection in selections)
            limit = get(options,:max_dimension,1000)
            count <= typemax(Int) && (limit == 0 || count <= limit) ||
                throw(ArgumentError("joint retain selection exceeds max_dimension; increase it explicitly"))
            vec([Tuple(reverse(indices)) for indices in Iterators.product(reverse(selections)...)])
        end
        selection = retained_states(selection)
        sources = (source,)
        options = merge(options,(;selection))
    elseif operation === :combine
        length(sources) >= 2 || throw(ArgumentError("combine requires at least two inputs"))
        owners = reduce(vcat,declaration_owners.(sources);init=Symbol[])
        allunique(owners) || throw(ArgumentError("overlapping physical owners in combine"))
    elseif operation === :symbolic
        length(sources) == 2 || throw(ArgumentError("symbolic requires a source and an SQT procedure"))
        source,procedure = sources
        declaration_is_numerical(source) && throw(ArgumentError("symbolic cannot follow a numerical boundary; move the procedure before retain or numerical"))
        recipe_symbolic_procedure(procedure)
        procedure_options = (; (key=>value for (key,value) in pairs(options) if key in RECIPE_SYMBOLIC_OPTIONS)...)
        procedure = capture_procedure_for_owners(procedure,declaration_owners(source);procedure_options...)
        sources = (source,)
        options = (; (key=>value for (key,value) in pairs(options) if !(key in RECIPE_SYMBOLIC_OPTIONS))...,procedure)
    elseif operation === :numerical
        length(sources) == 1 || throw(ArgumentError("numerical requires exactly one source"))
        all(key -> key in (:dimension,:dimensions,:representations),keys(options)) || throw(ArgumentError("unsupported numerical option"))
        haskey(options,:dimension) && haskey(options,:dimensions) && throw(ArgumentError("supply dimension or dimensions, not both"))
        isempty(get(options,:representations,())) || throw(ArgumentError("numerical representations are not supported; use the existing component operator representation"))
        owners = declaration_owners(only(sources))
        dimensions = haskey(options,:dimension) ? (options.dimension,) : get(options,:dimensions,nothing)
        if !isnothing(dimensions)
            dimensions isa Tuple && length(dimensions) == length(owners) || throw(ArgumentError("numerical dimensions require one ordered dimension per physical component"))
            all(d -> d isa Integer && !(d isa Bool) && 0 < d <= typemax(Int),dimensions) || throw(ArgumentError("numerical dimensions must be positive representable integers"))
            declaration_is_numerical(only(sources)) && throw(ArgumentError("construction dimensions must be declared before retained-state projection"))
        end
        options = (;dimensions)
    end
    declaration = RecipeDeclaration(operation,sources,capture_declaration_value(options),operation,gensym(operation))
    push!(declarations,declaration)
    return declaration
end

function materialize_declaration(device, source, dimensions, directives=(), inherited=())
    source = recipe_declaration_source(source)
    source isa Recipe && return source
    if source isa Union{Component,Symbol}
        owner = component_name(device,source)
        initial_dims = haskey(dimensions,owner) ? Dict(owner=>dimensions[owner]) : Dict{Symbol,Int}()
        return only(Recipe(device,[source];initial_dims).inputs).recipe
    end
    source isa RecipeDeclaration || throw(ArgumentError("unsupported recipe declaration $(typeof(source))"))
    operation,options = source.operation,source.options
    if operation === :nested
        return materialize_declaration(device,only(source.sources),dimensions,directives,
            (inherited...,options.directives...))
    elseif operation === :free
        captured = (directives...,options.directives...)
        result = materialize_declaration(device,only(source.sources),dimensions,captured,inherited)
        known = recipe_input_variables(result,device.components)
        all(pair -> first(pair) in known,options.directives) || throw(ArgumentError("@free contains unknown recipe parameters"))
        all(pair -> declaration_has_free_projection(result,first(pair)),options.directives) ||
            throw(ArgumentError("@free must affect at least one subsequent retain"))
        return result
    elseif operation === :numerical
        local_dimensions = copy(dimensions)
        if !isnothing(options.dimensions)
            merge!(local_dimensions,Dict(zip(declaration_owners(only(source.sources)),options.dimensions)))
        end
        upstream = materialize_declaration(device,only(source.sources),local_dimensions,directives,inherited)
        return upstream
    elseif operation === :retain
        original = only(source.sources)
        active = (get(options,:_free_directives,())...,inherited...)
        upstream = if original isa Union{Component,Symbol} && isempty(active) && isempty(directives)
            nothing
        else
            materialize_declaration(device,original,dimensions,directives,inherited)
        end
        kwargs = declaration_projection_options(options,upstream,device,directives,inherited)
        if original isa Union{Component,Symbol}
            owner = component_name(device,original)
            initial_dims = haskey(dimensions,owner) ? Dict(owner=>dimensions[owner]) : Dict{Symbol,Int}()
            return Recipe(device,[original];states=Dict(owner=>options.selection),initial_dims,kwargs...)
        end
        return Recipe(device,upstream;states=options.selection,kwargs...)
    elseif operation === :symbolic
        original = only(source.sources)
        kwargs = Base.structdiff(options,(;procedure=nothing))
        if original isa Union{Component,Symbol}
            owner = component_name(device,original)
            initial_dims = haskey(dimensions,owner) ? Dict(owner=>dimensions[owner]) : Dict{Symbol,Int}()
            return Recipe(device,[original];procedure=options.procedure,initial_dims,kwargs...)
        end
        return Recipe(device,materialize_declaration(device,original,dimensions,directives,inherited);procedure=options.procedure,kwargs...)
    end
    aliases = Symbol[]
    children = Recipe[]
    for (index,input) in enumerate(source.sources)
        alias = input isa RecipeDeclaration ? input.alias : input isa Component ? input.name : Symbol(:input,index)
        alias in aliases && (alias = Symbol(alias,:_,index))
        push!(aliases,alias)
        push!(children,materialize_declaration(device,input,dimensions,directives,inherited))
    end
    return Recipe(device,NamedTuple{Tuple(aliases)}(Tuple(children));options...)
end
