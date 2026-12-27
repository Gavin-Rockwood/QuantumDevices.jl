const RECIPE_FACTORY_OPTIONS = (:parameters,:max_dimension,:dressing,
    :dressing_options,:control_maps,:name)
const RECIPE_SYMBOLIC_OPTIONS = (:systems,:bindings,:assumptions,:mode)
const RECIPE_COMPONENT_OPTIONS = (:inputs,:initial_dims,:interactions)

function recipe_factory_signature(header)
    if Meta.isexpr(header,:call) && !isempty(header.args) && first(header.args) isa Symbol
        name,components = first(header.args),Tuple(header.args[2:end])
        Base.isidentifier(name) || throw(ArgumentError("@recipe factory name must be a simple identifier"))
    elseif Meta.isexpr(header,:tuple)
        name,components = nothing,Tuple(header.args)
    else
        throw(ArgumentError("use @recipe name(q, ...) begin ... end or @recipe (q, ...) begin ... end"))
    end
    !isempty(components) && all(component -> component isa Symbol && Base.isidentifier(component) &&
        !all(==('_'),string(component)),components) && allunique(components) ||
        throw(ArgumentError("@recipe requires distinct, simple component argument names"))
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
    Meta.isexpr(body,:block) || throw(ArgumentError("@recipe requires a begin ... end block"))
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
    count > 0 || throw(ArgumentError("@recipe requires at least one @step declaration"))
    push!(statements,Expr(:return,current))
    return Expr(:block,statements...)
end

"""
    @recipe low_levels(q) begin
        @step symbolic approximation
        @step retain 0:2
    end

Define the ordinary factory `low_levels(device, q)`, returning an existing
`Recipe` tree. The anonymous form `@recipe (q,) begin ... end` returns a factory.
Local assignments and step options are evaluated once when the factory is called.
Construction keeps SQT procedures dormant; `derive` or `build` executes them.

`symbolic procedure` creates a symbolic stage, and `retain selection` selects the
preceding stage's output. A first retain on one component selects that component.
On multiple components it selects a default composition's combined output; use
an explicit first `combine` step to configure the initial composition, including
`inputs=(; ...)` branches. Step options forward to the corresponding `Recipe`
constructor. Keep selections in `retain` steps, rather than `states=` options.
The factory's `device` argument is available inside the block.
"""
macro recipe(arguments...)
    length(arguments) == 2 || throw(ArgumentError("@recipe requires a factory header and begin ... end block"))
    name,components = recipe_factory_signature(first(arguments))
    device = :device
    body = recipe_factory_body(last(arguments),device,components)
    signature = isnothing(name) ? Expr(:tuple,device,components...) : Expr(:call,name,device,components...)
    return esc(isnothing(name) ? Expr(:->,signature,body) : Expr(:function,signature,body))
end
