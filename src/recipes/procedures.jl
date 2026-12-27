"""
    capture_procedure(source; systems=(), bindings=(;), assumptions=(), mode=:same_basis)

Capture a canonical SQT procedure declaration and explicit data bindings. `source`
may be a procedure, declaration tree, IO, or YAML text; strings are never paths.
Construction validates syntax and names without loading or executing a procedure.
`mode=:same_basis` preserves physical declarations; `:analysis` permits formal
representation changes and cannot be built numerically. Assumptions are recorded
validity conditions; pass relations to individual steps to affect their algebra.
External functions and custom executable objects are not supported bindings.
"""
function capture_procedure(source; systems=(), bindings=(;), assumptions=(), mode=:same_basis)
    mode in (:same_basis, :analysis) || throw(ArgumentError("procedure mode must be :same_basis or :analysis"))
    systems = Tuple(systems)
    all(owner -> owner isa Symbol, systems) && allunique(systems) ||
        throw(ArgumentError("procedure systems must be distinct physical owner Symbols"))
    tree = procedure_declaration(source)
    required = Tuple(SQT.procedure_bindings(tree))
    bindings isa Union{NamedTuple,AbstractDict} && all(key -> key isa Symbol, keys(bindings)) ||
        throw(ArgumentError("procedure bindings must be a NamedTuple or Symbol-keyed dictionary"))
    missing = setdiff(required, Tuple(keys(bindings)))
    extra = setdiff(Tuple(keys(bindings)), required)
    isempty(missing) && isempty(extra) || throw(ArgumentError(
        "procedure bindings disagree with declaration: missing=$(missing), extra=$(extra)"))
    captured = NamedTuple{required}(Tuple(capture_procedure_value(bindings[name]) for name in required))
    count = length(procedure_parameters(tree))
    length(systems) == count ||
        throw(ArgumentError("procedure declares $count algebra inputs but selects $(length(systems)) systems"))
    assumptions isa Tuple || throw(ArgumentError("procedure assumptions must be a tuple"))
    captured_assumptions = map(capture_procedure_value, assumptions)
    io = IOBuffer()
    SQT.save_procedure(io, tree)
    return (;yaml=String(take!(io)),systems,bindings=captured,assumptions=captured_assumptions,mode)
end

procedure_declaration(source::Expr) = deepcopy(source)
procedure_declaration(source::AbstractString) = SQT.procedure_tree(IOBuffer(source))
procedure_declaration(source::IO) = SQT.procedure_tree(source)
procedure_declaration(source) = SQT.procedure_tree(source)

function procedure_parameters(tree::Expr)
    # procedure_bindings validates this grammar before callers inspect the header.
    length(tree.args) == 3 && return ()
    header = tree.args[3]
    header isa Symbol && return ()
    return header.head === :tuple ? Tuple(header.args) : Tuple(header.args[2:end])
end

const PROCEDURE_DATA_FIELDS = (:yaml,:systems,:bindings,:assumptions,:mode)
is_procedure_data(value) = value isa NamedTuple && length(keys(value)) == length(PROCEDURE_DATA_FIELDS) &&
    all(name -> haskey(value,name),PROCEDURE_DATA_FIELDS)

restore_recipe_procedure(declaration, systems, bindings, assumptions, mode) =
    capture_procedure(declaration; systems, bindings, assumptions, mode)
function restore_recipe_procedure(data::NamedTuple)
    is_procedure_data(data) || throw(ArgumentError("expected captured procedure fields yaml, systems, bindings, assumptions, mode"))
    return restore_recipe_procedure(data.yaml,data.systems,data.bindings,data.assumptions,data.mode)
end

"""Capture a raw procedure using the physical owners in the caller's input order."""
function capture_procedure_for_owners(source, owners; systems=nothing, bindings=(;), assumptions=(), mode=:same_basis)
    if source isa NamedTuple
        data = restore_recipe_procedure(source)
        return capture_procedure(data.yaml;
            systems=isnothing(systems) ? data.systems : systems,
            bindings=isempty(bindings) ? data.bindings : bindings,
            assumptions=isempty(assumptions) ? data.assumptions : assumptions,
            mode=mode === :same_basis ? data.mode : mode)
    end
    tree = procedure_declaration(source)
    SQT.procedure_bindings(tree)
    count = length(procedure_parameters(tree))
    selected = isnothing(systems) ? (count == 0 ? () : Tuple(owners)) : systems
    return capture_procedure(tree;systems=selected,bindings,assumptions,mode)
end

capture_procedure_value(value::Union{Nothing,Missing,Symbol,String,Bool}) = value
capture_procedure_value(value::Num) = value
capture_procedure_value(value::Number) = deepcopy(value)
capture_procedure_value(value::DeviceExpr) = unbound_procedure_expression(value)
capture_procedure_value(value::Tuple) = map(capture_procedure_value, value)
capture_procedure_value(value::NamedTuple) = map(capture_procedure_value, value)
capture_procedure_value(value::Pair) = capture_procedure_value(first(value)) => capture_procedure_value(last(value))
capture_procedure_value(value::AbstractDict) = RecipeMap(Dict(
    capture_procedure_value(key) => capture_procedure_value(item) for (key,item) in value))
capture_procedure_value(value::AbstractVector) = RecipeVector(map(capture_procedure_value, value))
function capture_procedure_value(value::SQT.Property)
    value.predicate isa Symbol || throw(ArgumentError("procedure relation predicates must be data Symbols"))
    return SQT.Property(value.predicate, map(capture_procedure_value, value.parameters)...)
end
function capture_procedure_value(value::SQT.Assumption)
    subject,property = capture_procedure_value(value.subject),capture_procedure_value(value.property)
    if subject isa Number && !(subject isa Num) && isempty(scalar_variables(subject))
        invalid = property.predicate === :nonzero && iszero(subject)
        invalid |= property.predicate === :nonnegative && (!(subject isa Real) || !(subject >= 0))
        invalid && throw(ArgumentError("concrete procedure assumption $(property.predicate) is false for $subject"))
    end
    return SQT.Assumption(subject,property)
end
capture_procedure_value(value::SQT.Equation) = SQT.Equation(
    capture_procedure_value(value.left), capture_procedure_value(value.right))
capture_procedure_value(value::SQT.RewriteRule) = SQT.RewriteRule(
    capture_procedure_value(value.from), capture_procedure_value(value.to);
    premises=map(capture_procedure_value,value.premises))
capture_procedure_value(value::SQT.Relations) = SQT.Relations(
    assumptions=map(capture_procedure_value,value.assumptions),
    equations=map(capture_procedure_value,value.equations), rules=map(capture_procedure_value,value.rules))
function capture_procedure_value(value)
    throw(ArgumentError("unsupported procedure binding or assumption $(typeof(value)); supply scalar/symbolic data, collections, or simple SQT relations; executable bindings require explicit trusted codec support"))
end

function procedure_value_key(value)
    value isa DeviceExpr && return (:expression,expression_key(value))
    value isa NamedTuple && return (:namedtuple,keys(value),map(procedure_value_key,values(value)))
    value isa AbstractDict && return (:dictionary,Dict(procedure_value_key(key) => procedure_value_key(item) for (key,item) in value))
    value isa AbstractVector && return (:vector,Tuple(procedure_value_key(item) for item in value))
    value isa Tuple && return (:tuple,map(procedure_value_key,value))
    value isa Pair && return (:pair,procedure_value_key(first(value)),procedure_value_key(last(value)))
    if value isa Union{SQT.Property,SQT.Assumption,SQT.Equation,SQT.RewriteRule,SQT.Relations}
        return (nameof(typeof(value)),Tuple(procedure_value_key(getfield(value,name)) for name in fieldnames(typeof(value))))
    end
    return value
end
procedure_key(spec) = (spec.yaml, spec.systems,
    procedure_value_key(spec.bindings), procedure_value_key(spec.assumptions), spec.mode)

"""Create an SQT algebra with a component's declared physical atoms, without matrices."""
function component_algebra(component)
    names = Tuple(sort!(Symbol.(collect(keys(component.operators)));by=string))
    operators = NamedTuple{names}(Tuple(operator_expression(operator_reference(component.operators[string(name)])) for name in names))
    return SQT.QAlgebra(operator_space(component.name); operators)
end

function procedure_systems(spec, components, owners)
    available = Tuple(sort!(collect(owners);by=string))
    count = length(procedure_parameters(procedure_declaration(spec.yaml)))
    selected = spec.systems
    length(selected) == count || throw(ArgumentError("procedure expects $count ordered systems; specify systems=(...) explicitly"))
    return Tuple(begin
        owner in available && haskey(components,owner) ||
            throw(ArgumentError("procedure system $owner is absent from this recipe occurrence"))
        component_algebra(components[owner])
    end for owner in selected)
end

function procedure_members(systems)
    return Tuple(atom for system in systems for atom in values(system.operators))
end

"""Bind physical atoms simultaneously, including atoms equal to an algebra member."""
function bind_procedure_input(H::DeviceExpr, systems; path=())
    members = Dict(operator_reference(atom) => atom for atom in procedure_members(systems))
    participating = Set(physical_ref(ref).owner for ref in keys(members))
    replacements = Dict{DeviceExpr,DeviceExpr}()
    for atom in expression_atoms(H)
        ref = operator_reference(atom)
        ref isa OperatorRef || throw(ArgumentError("procedure at $path requires physical input atoms, received scoped $ref"))
        if ref.owner in participating
            haskey(members,ref) || throw(ArgumentError("procedure at $path has no declaration for $ref"))
            replacements[atom] = members[ref]
        end
    end
    return isempty(replacements) ? H : SQT.substitute(H,replacements)
end

# Snapshot capture validates lexical scopes before this physical algebra binding.
function bind_procedure_value(value, systems; path=())
    return _map_procedure_value(value) do expression
        atom = expression isa BoundOperatorRef ? bound_operator(expression) : expression
        bind_procedure_input(physical_expression(atom),systems;path)
    end
end

# A procedure's local algebra must never leak into a downstream occurrence.
function unbound_procedure_expression(expression::DeviceExpr)
    if expression.method === identity
        node = expression_node(expression)
        first(node) === :op && return operator_expression(node[2])
        return DeviceExpr(identity, expression.arguments)
    end
    arguments = map(item -> item isa DeviceExpr ? unbound_procedure_expression(item) : item, expression.arguments)
    return DeviceExpr(expression.method,arguments)
end

function validate_procedure_output(output, expanded, H, systems, path)
    output isa DeviceExpr && expanded isa DeviceExpr ||
        throw(ArgumentError("procedure at $path must return a canonical quantum expression"))
    declared = union(Set(refs(H,:op)), Set(operator_reference(atom) for atom in procedure_members(systems)))
    allowed_owners = union(expression_owners(H), Set(physical_ref(ref).owner for ref in declared))
    for expression in (output,expanded)
        issubset(expression_owners(expression),allowed_owners) ||
            throw(ArgumentError("same-basis procedure at $path introduced a new operator space; use mode=:analysis"))
        issubset(refs(expression,:op),declared) ||
            throw(ArgumentError("same-basis procedure at $path introduced undeclared operators; use mode=:analysis"))
    end
    issubset(refs(expanded,:param),refs(H,:param)) ||
        throw(ArgumentError("procedure at $path leaves new free scalar inputs after expanding shorthand definitions"))
    return nothing
end

function procedure_name(spec)
    tree = procedure_declaration(spec.yaml)
    length(tree.args) == 3 && return :anonymous
    header = tree.args[3]
    return header isa Symbol ? header : header.head === :call ? first(header.args) : :anonymous
end

function run_procedure(spec, H::DeviceExpr, systems; path=())
    try
        all(ref -> ref isa OperatorRef,refs(H,:op)) ||
            throw(ArgumentError("procedure input must use physical operators after recipe scope resolution"))
        tree = procedure_declaration(spec.yaml)
        input = isempty(systems) ? H : bind_procedure_input(H,systems;path)
        bindings = bind_procedure_value(thaw_recipe_value(spec.bindings),systems;path)
        callable = SQT.load_procedure(tree; bindings)
        output,history = callable(input,systems...)
        output isa DeviceExpr || throw(ArgumentError("procedure must return a canonical quantum expression"))
        expanded = SQT.substitute(output,history)
        if spec.mode === :same_basis
            validate_procedure_output(output,expanded,H,systems,path)
            original_conditions = SQT.domain_conditions(expanded)
            output = unbound_procedure_expression(output)
            expanded = unbound_procedure_expression(expanded)
            isequal(SQT.domain_conditions(expanded),original_conditions) ||
                throw(ArgumentError("removing local algebra changed procedure domain conditions"))
        end
        return (;input=H,output,history,expanded)
    catch error
        error isa InterruptException && rethrow()
        throw(ArgumentError("procedure $(procedure_name(spec)) at $path failed: $(sprint(showerror,error))"))
    end
end

function procedure_environment()
    return (;julia=string(VERSION), quantumdevices=string(Base.pkgversion(@__MODULE__)),
        symbolicquantumtheory=string(Base.pkgversion(SQT)),symbolics=string(Base.pkgversion(Symbolics)),
        expected_sqt_revision="ce42b834f988d7fad6eeb3305cb7a6fbb00f2db0")
end

function procedure_system_record(system)
    owner = identity_owner(SQT.operator(SQT.identitymap(system.space)))
    members = Tuple(name => unbound_procedure_expression(atom) for (name,atom) in pairs(system.operators))
    return (;owner,members)
end

function procedure_history_value(value)
    value isa Function && return (;operation=Symbol(nameof(value)))
    value isa DeviceExpr && return unbound_procedure_expression(value)
    value isa NamedTuple && return map(procedure_history_value,value)
    value isa Tuple && return map(procedure_history_value,value)
    value isa Pair && return procedure_history_value(first(value)) => procedure_history_value(last(value))
    value isa AbstractDict && return Tuple(procedure_history_value(key) => procedure_history_value(item) for (key,item) in value)
    value isa AbstractVector && return Tuple(procedure_history_value(item) for item in value)
    return capture_procedure_value(value)
end

"""Capture portable, immutable provenance without retaining a mutable SQT history."""
function derivation_record(result, spec, systems)
    history = result.history
    steps = Tuple((;operation=Symbol(nameof(step.operation)),args=procedure_history_value(step.args),
        kwargs=procedure_history_value(step.kwargs)) for step in history.steps)
    return (;input=unbound_procedure_expression(result.input),output=unbound_procedure_expression(result.output),
        expanded=unbound_procedure_expression(result.expanded),definitions=Tuple(history.definitions),
        stages=Tuple(history.stages),steps,systems=map(procedure_system_record,systems),
        assumptions=spec.assumptions,environment=procedure_environment())
end

function replay_record(record, spec; path=())
    systems = map(record.systems) do declaration
        names = Tuple(first(pair) for pair in declaration.members)
        operators = NamedTuple{names}(Tuple(last(pair) for pair in declaration.members))
        SQT.QAlgebra(operator_space(declaration.owner);operators)
    end
    result = run_procedure(spec,record.input,systems;path)
    replayed = derivation_record(result,spec,systems)
    fields = (:input,:output,:expanded,:definitions,:stages,:steps,:systems,:assumptions)
    difference = findfirst(name -> !isequal(procedure_value_key(getproperty(record,name)),
        procedure_value_key(getproperty(replayed,name))),fields)
    first_difference = isnothing(difference) ? nothing : fields[difference]
    environment_matches = isequal(record.environment,replayed.environment)
    return (;result,matches=isnothing(first_difference),environment_matches,first_difference)
end
