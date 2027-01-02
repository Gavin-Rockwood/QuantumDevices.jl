const RECIPE_FACTORY_OPTIONS = (:parameters,:max_dimension,:dressing,
    :dressing_options,:control_maps,:name)
const RECIPE_SYMBOLIC_OPTIONS = (:systems,:bindings,:assumptions,:mode)
const RECIPE_COMPONENT_OPTIONS = (:inputs,:initial_dims,:interactions)

function recipe_factory_signature(header)
    if Meta.isexpr(header,:call) && !isempty(header.args) && first(header.args) isa Symbol
        name,components = first(header.args),Tuple(argument for argument in header.args[2:end] if !Meta.isexpr(argument,:parameters))
        Base.isidentifier(name) || throw(ArgumentError("@model_recipe factory name must be a simple identifier"))
    elseif Meta.isexpr(header,:tuple)
        name,components = nothing,Tuple(argument for argument in header.args if !Meta.isexpr(argument,:parameters))
    else
        throw(ArgumentError("use @model_recipe name(q, ...) begin ... end or @model_recipe (q, ...) begin ... end"))
    end
    !isempty(components) && all(component -> component isa Symbol && Base.isidentifier(component) &&
        !all(==('_'),string(component)),components) && allunique(components) ||
        throw(ArgumentError("@model_recipe requires distinct, simple component argument names"))
    :device in components && throw(ArgumentError("device is the first factory argument; choose another component argument name"))
    return name,components
end

function recipe_step_parts(entry)
    Meta.isexpr(entry,:macrocall) && length(entry.args) >= 3 &&
        first(entry.args) === Symbol("@step") ||
        throw(ArgumentError("a recipe body accepts local assignments and @step symbolic, retain, or combine declarations"))
    kind = entry.args[3]
    kind in (:symbolic,:retain,:combine) || throw(ArgumentError(
        "unknown recipe step $(repr(kind)); use symbolic, retain, or combine"))
    positional,keywords = recipe_step_keywords(entry.args[4:end],kind)
    expected = kind === :combine ? 0 : 1
    length(positional) == expected || throw(ArgumentError(kind === :combine ?
        "@step combine accepts explicit keyword options only" :
        "@step $kind requires exactly one $(kind === :symbolic ? "procedure" : "selection"), followed by keyword options"))
    return kind,positional,keywords
end

function recipe_step_keywords(arguments,kind)
    positional = Any[]
    keywords = Pair{Symbol,Any}[]
    for argument in arguments
        if Meta.isexpr(argument,:(=),2) || Meta.isexpr(argument,:kw,2)
            key,value = argument.args
            key isa Symbol && Base.isidentifier(key) || throw(ArgumentError("recipe step options require simple keyword names"))
            any(pair -> first(pair) === key,keywords) && throw(ArgumentError("duplicate $kind option: $key"))
            key === :states && throw(ArgumentError("use @step retain selection instead of states= on a recipe step"))
            key === :procedure && throw(ArgumentError("use @step symbolic procedure instead of procedure= on a recipe step"))
            push!(keywords,key=>value)
        else
            isempty(keywords) || throw(ArgumentError("put the $kind procedure or selection before its keyword options"))
            Meta.isexpr(argument,:...) && throw(ArgumentError("recipe steps require explicit key=value options; keyword splats are unsupported"))
            push!(positional,argument)
        end
    end
    return positional,keywords
end

function recipe_assignment(entry)
    Meta.isexpr(entry,:(=),2) || return false
    lhs = first(entry.args)
    names = Meta.isexpr(lhs,:tuple) ? Tuple(lhs.args) : (lhs,)
    !isempty(names) && all(name -> name isa Symbol && Base.isidentifier(name),names) && allunique(names) ||
        throw(ArgumentError("recipe local assignments require a simple name or distinct tuple of names"))
    return true
end

function recipe_factory_call(arguments,keywords)
    call = Expr(:call,GlobalRef(@__MODULE__,:Recipe))
    isempty(keywords) || push!(call.args,Expr(:parameters,(Expr(:kw,key,value) for (key,value) in keywords)...))
    append!(call.args,arguments)
    return call
end

function recipe_symbolic_procedure(procedure)
    procedure isa SQT.StoredProcedure || throw(ArgumentError(
        "@step symbolic requires an SQT @procedure; use combine or retain for numerical stages"))
    return procedure
end

function lower_recipe_step(kind,positional,keywords,current,device,components,is_first)
    kind === :combine && !is_first && throw(ArgumentError("@step combine must be the first recipe step; later steps consume the current recipe"))
    component_options = is_first && kind !== :retain ? RECIPE_COMPONENT_OPTIONS :
        is_first && length(components) == 1 ? (:initial_dims,) : ()
    allowed = (RECIPE_FACTORY_OPTIONS...,
        (kind === :symbolic ? RECIPE_SYMBOLIC_OPTIONS : ())...,component_options...)
    for (key,_) in keywords
        kind === :retain && key in (:inputs,:interactions) && throw(ArgumentError(
            "unsupported retain option $key: retain is a pure selection; configure an initial @step combine"))
        kind === :symbolic && !is_first && key === :interactions && throw(ArgumentError(
            "unsupported symbolic option interactions: later symbolic steps cannot join inputs; use an initial @step combine"))
        key in allowed || throw(ArgumentError("unsupported $kind option $key at this stage"))
    end
    inputs = Expr(:vect,components...)
    if kind === :combine
        return recipe_factory_call((device,inputs),keywords)
    elseif kind === :symbolic
        procedure = Expr(:call,GlobalRef(@__MODULE__,:recipe_symbolic_procedure),only(positional))
        arguments = is_first ? (device,inputs,procedure) : (current,procedure)
        return recipe_factory_call(arguments,keywords)
    end
    selection = only(positional)
    if is_first && length(components) == 1
        assignment = Expr(:call,GlobalRef(Base,:(=>)),only(components),selection)
        states = Expr(:call,GlobalRef(Base,:Dict),assignment)
        return recipe_factory_call((device,inputs),[:states=>states;keywords])
    end
    upstream = is_first ? recipe_factory_call((device,inputs),()) : current
    return recipe_factory_call((upstream,),[:states=>selection;keywords])
end

function recipe_factory_body(body,device,components)
    Meta.isexpr(body,:block) || throw(ArgumentError("@model_recipe requires a begin ... end block"))
    current = gensym(:recipe)
    statements = Any[]
    count = 0
    for entry in body.args
        if entry isa LineNumberNode
            push!(statements,entry)
        elseif recipe_assignment(entry)
            lhs = first(entry.args)
            names = Meta.isexpr(lhs,:tuple) ? Tuple(lhs.args) : (lhs,)
            any(name -> name === device || name in components,names) && throw(ArgumentError(
                "recipe local assignments cannot shadow device or header component arguments"))
            push!(statements,entry)
        else
            kind,positional,keywords = recipe_step_parts(entry)
            count += 1
            value = lower_recipe_step(kind,positional,keywords,current,device,components,count == 1)
            push!(statements,Expr(:(=),current,value))
        end
    end
    count > 0 || throw(ArgumentError("@model_recipe requires at least one @step declaration"))
    push!(statements,Expr(:return,current))
    return Expr(:block,statements...)
end


function recipe_header_keywords(header)
    parameters = [argument for argument in header.args if Meta.isexpr(argument,:parameters)]
    isempty(parameters) && return (),()
    keywords = Tuple(only(parameters).args)
    names = Tuple(keyword isa Symbol ? keyword :
        Meta.isexpr(keyword,:kw,2) || Meta.isexpr(keyword,:(=),2) ? first(keyword.args) : nothing for keyword in keywords)
    all(name -> name isa Symbol && Base.isidentifier(name),names) && allunique(names) ||
        throw(ArgumentError("recipe keyword arguments require distinct simple names"))
    return keywords,names
end

function lower_recipe_role_properties(expression, components)
    expression isa Expr || return expression
    expression.head in (:macrocall,:quote) && return expression
    if Meta.isexpr(expression,:.,2) && first(expression.args) in components && last(expression.args) isa QuoteNode
        return Expr(:call,GlobalRef(@__MODULE__,:recipe_role_property),expression.args...)
    end
    return Expr(expression.head,(lower_recipe_role_properties(argument,components) for argument in expression.args)...)
end

function declaration_recipe_body(body, device, components, keyword_names)
    entries = [entry for entry in body.args if !(entry isa LineNumberNode)]
    !isempty(entries) && Meta.isexpr(last(entries),:return,1) ||
        throw(ArgumentError("function-style @model_recipe requires one final explicit return"))
    count(entry -> Meta.isexpr(entry,:return),entries) == 1 ||
        throw(ArgumentError("function-style @model_recipe requires one final explicit return"))
    declarations = gensym(:declarations)
    free_context = gensym(:free_context)
    statements = Any[:($declarations = $(GlobalRef(@__MODULE__,:RecipeDeclaration))[]),
        :($free_context = $(GlobalRef(@__MODULE__,:recipe_free_context))())]
    for operation in RECIPE_OPERATION_NAMES
        push!(statements,:($operation = (sources...; options...) ->
            $(GlobalRef(@__MODULE__,:recipe_operation!))($declarations,$free_context,$(QuoteNode(operation)),sources...;options...)))
    end
    inputs = Expr(:tuple,Expr(:parameters,(Expr(:kw,name,name) for name in components)...))
    options = Expr(:tuple,Expr(:parameters,(Expr(:kw,name,name) for name in keyword_names)...))
    for entry in body.args
        if entry isa LineNumberNode
            push!(statements,entry)
        elseif Meta.isexpr(entry,:return,1)
            value = lower_recipe_role_properties(only(entry.args),components)
            value = Expr(:call,GlobalRef(@__MODULE__,:capture_free_subrecipe),value,free_context)
            prepared = Expr(:call,GlobalRef(@__MODULE__,:finish_prepared_recipe),value,inputs,options,declarations,free_context)
            result = device === nothing ? prepared : Expr(:call,GlobalRef(@__MODULE__,:materialize_recipe),device,prepared)
            push!(statements,Expr(:return,result))
        elseif Meta.isexpr(entry,:macrocall) && first(entry.args) === Symbol("@free")
            references = entry.args[3:end]
            isempty(references) && throw(ArgumentError("@free requires at least one atomic parameter"))
            lowered = map(reference -> lower_recipe_role_properties(reference,components),references)
            push!(statements,Expr(:call,GlobalRef(@__MODULE__,:recipe_free!),free_context,lowered...))
        elseif recipe_assignment(entry)
            lhs,rhs = entry.args
            names = Meta.isexpr(lhs,:tuple) ? Tuple(lhs.args) : (lhs,)
            any(name -> name === :device || name in components || name in keyword_names || name in RECIPE_OPERATION_NAMES,names) &&
                throw(ArgumentError("recipe local assignments cannot shadow header arguments or local operations"))
            rhs = lower_recipe_role_properties(rhs,components)
            rhs = Expr(:call,GlobalRef(@__MODULE__,:capture_free_subrecipe),rhs,free_context)
            label = Meta.isexpr(lhs,:tuple) ? QuoteNode(names) : QuoteNode(lhs)
            named = Expr(:call,GlobalRef(@__MODULE__,:named_recipe_declaration),rhs,label,declarations)
            push!(statements,Expr(:(=),lhs,named))
        else
            throw(ArgumentError("function-style @model_recipe accepts local assignments, @free directives, and one final return; do not mix @step and function-style declarations"))
        end
    end
    return Expr(:block,statements...)
end

function recipe_method_signature(name, arguments, keywords)
    signature = Expr(:call,name)
    isempty(keywords) || push!(signature.args,Expr(:parameters,keywords...))
    append!(signature.args,arguments)
    return signature
end

"""
    @model_recipe levels(q; cutoff=0:2) begin
        mode = symbolic(q, approximation)
        return retain(mode, cutoff)
    end

Define a callable `Recipe` object `levels` with `.name`, `.inputs` role names,
and `.keywords` metadata. `levels(q; cutoff=0:2)` returns a
[`PreparedRecipe`](@ref), and a device-first factory `levels(device, q; ...)`
returning an ordinary [`Recipe`](@ref). The anonymous header `(q,)` returns a
callable recipe object with the same two call forms. Arguments, keyword values and intermediate
assignments are evaluated once at invocation; numerical work begins at `build`.

The locally bound operations are `retain(source, selection, ...)`,
`combine(left, right, ...; interactions=...)`, `symbolic(source, procedure; ...)`,
and `numerical(source; dimension=..., dimensions=...)`. Named assignments retain
input aliases. Tuple sources in `retain((left,right), left_states, right_states)`
produce independent outputs; multiple selections on one source select Cartesian
occupation labels in argument order. `numerical` sets existing component
construction dimensions without building matrices. New operator representations
are unsupported. Symbolic procedures must precede numerical or retained stages.

Use one final explicit `return`; every declared stage and header role must feed
that result. Physical roles remain available for expressions such as
`q.variables["flux"]`, with `q.flux` shorthand for unambiguous undeclared fields.
Selections accept ordinary zero-based vectors or ranges. Projection options
`free`, `at`, and `parameters` forward to the corresponding Recipe constructor.
Use `@free q.flux` or `@free q.flux => reference_value` before dependent
retained stages to carry a physical parameter through those projections; omitting
a reference value uses its captured default. Inner SQT procedures keep their own `@free` syntax.

The original ordered `@step symbolic`, `@step retain`, `@step combine` grammar
continues to define callable recipes. Component-only calls defer the ordered
body until a device is supplied for materialization. It cannot be mixed with the explicit
return grammar. Inner SQT macros retain their own syntax and scope.
"""
macro model_recipe(arguments...)
    length(arguments) == 2 || throw(ArgumentError("@model_recipe requires a factory header and begin ... end block"))
    header,body = arguments
    name,components = recipe_factory_signature(header)
    keywords,keyword_names = recipe_header_keywords(header)
    isempty(intersect(components,keyword_names)) && !(:device in keyword_names) &&
        isempty(intersect((components...,keyword_names...),RECIPE_OPERATION_NAMES)) ||
        throw(ArgumentError("recipe header arguments cannot shadow device or local operation names"))
    Meta.isexpr(body,:block) || throw(ArgumentError("@model_recipe requires a begin ... end block"))
    entries = [entry for entry in body.args if !(entry isa LineNumberNode)]
    has_return = any(entry -> Meta.isexpr(entry,:return),entries)
    has_step = any(entry -> Meta.isexpr(entry,:macrocall) && first(entry.args) === Symbol("@step"),entries)
    has_step && has_return && throw(ArgumentError("do not mix @step and function-style recipe declarations"))
    device_argument = Expr(:(::),:device,GlobalRef(@__MODULE__,:QuantumDevice))
    device_body = has_return ? declaration_recipe_body(body,:device,components,keyword_names) : recipe_factory_body(body,:device,components)
    device_signature = Expr(:tuple,device_argument,components...)
    isempty(keywords) || pushfirst!(device_signature.args,Expr(:parameters,keywords...))
    device_factory = Expr(:->,device_signature,device_body)
    prepared_signature = Expr(:tuple,components...)
    isempty(keywords) || pushfirst!(prepared_signature.args,Expr(:parameters,keywords...))
    prepared_body = if has_return
        declaration_recipe_body(body,nothing,components,keyword_names)
    else
        inputs = Expr(:tuple,Expr(:parameters,(Expr(:kw,role,role) for role in components)...))
        options = Expr(:tuple,Expr(:parameters,(Expr(:kw,key,key) for key in keyword_names)...))
        Expr(:call,GlobalRef(@__MODULE__,:PreparedRecipe),
            Expr(:call,GlobalRef(@__MODULE__,:DeferredRecipe)),inputs,
            Expr(:call,GlobalRef(@__MODULE__,:capture_declaration_value),options))
    end
    prepared_factory = Expr(:->,prepared_signature,prepared_body)
    defaults = Expr(:tuple,Expr(:parameters,(Expr(:kw,first(keyword.args),QuoteNode(last(keyword.args)))
        for keyword in keywords if keyword isa Expr)...))
    value = Expr(:call,GlobalRef(@__MODULE__,:RawRecipe),QuoteNode(name),QuoteNode(components),
        QuoteNode(keyword_names),defaults,prepared_factory,device_factory,QuoteNode(body))
    return esc(isnothing(name) ? value : Expr(:(=),name,value))
end
