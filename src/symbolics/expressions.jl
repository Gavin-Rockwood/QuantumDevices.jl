"""An operator identity given by component owner and local operator name."""
struct OperatorRef
    owner::Symbol
    name::Symbol
end

"""An operator supplied by one input in a particular consuming recipe scope."""
struct BoundOperatorRef
    scope::Symbol
    input::Symbol
    physical::OperatorRef
end

const DeviceExpr = SQT.QExpr{SQT.CanonicalQuantumMechanics}

"""Transitional alias for the native canonical SymbolicQuantumTheory expression type."""
const Sym = DeviceExpr

operator_space(owner::Symbol) = SQT.HilbertSpace(owner; properties=(SQT.Property(:QDOwner, owner),))

"""Reference a local operator belonging to `owner`."""
op(owner::Symbol, name::Symbol) = SQT.operator(name, operator_space(owner);
    properties=(SQT.Property(:QDRef, owner, name),))

function bound_operator(ref::BoundOperatorRef)
    physical = ref.physical
    return SQT.operator(physical.name, operator_space(physical.owner);
        properties=(SQT.Property(:QDBoundRef, ref.scope, ref.input, physical.owner, physical.name),))
end

"""Return the native identity on a physical owner's operator space."""
operator_identity(owner::Symbol) = SQT.operator(SQT.identitymap(operator_space(owner)))

"""Insert a numerical or Symbolics scalar into a native quantum expression."""
val(n::Number) = DeviceExpr(n)
asym(s::DeviceExpr) = s
asym(n::Number) = val(n)

physical_ref(ref::OperatorRef) = ref
physical_ref(ref::BoundOperatorRef) = ref.physical
operator_expression(ref::OperatorRef) = op(ref.owner, ref.name)
operator_expression(ref::BoundOperatorRef) = bound_operator(ref)

"""Recover the validated physical or scoped identity of a named native atom."""
function operator_reference(atom::DeviceExpr)
    tags = filter(p -> p.predicate in (:QDRef, :QDBoundRef), SQT.operator_properties(atom))
    length(tags) == 1 || throw(ArgumentError("operator must declare exactly one QuantumDevices reference"))
    tag = only(tags)
    expected_length = tag.predicate === :QDRef ? 2 : 4
    length(tag.parameters) == expected_length && all(x -> x isa Symbol, tag.parameters) ||
        throw(ArgumentError("invalid QuantumDevices operator reference property"))
    ref = tag.predicate === :QDRef ? OperatorRef(tag.parameters...) :
        BoundOperatorRef(tag.parameters[1], tag.parameters[2], OperatorRef(tag.parameters[3:4]...))
    isequal(atom, operator_expression(ref)) ||
        throw(ArgumentError("operator declaration disagrees with its QuantumDevices reference"))
    return ref
end

function identity_owner(expression::DeviceExpr)
    supports = SQT.domain(expression)
    length(supports) == 1 || throw(ArgumentError("expected a local typed identity"))
    space = only(supports)
    tags = filter(p -> p.predicate === :QDOwner, space.properties)
    length(tags) == 1 && length(only(tags).parameters) == 1 ||
        throw(ArgumentError("identity is not on a QuantumDevices operator space"))
    owner = only(only(tags).parameters)
    owner isa Symbol && isequal(space, operator_space(owner)) ||
        throw(ArgumentError("invalid QuantumDevices identity space"))
    return owner
end

# A small inspection protocol shared by persistence, labels and content keys.
# It preserves written operands; product expansion belongs only at lowering.
function expression_node(expression::DeviceExpr)
    method, arguments = expression.method, expression.arguments
    if method === identity
        value = only(arguments)
        value isa Number && return (:val, value)
        SQT.is_identity_operator(expression) && return (:identity, identity_owner(expression))
        if isequal(SQT.coefficient(expression), 0)
            return (:call, *, val(0), operator_identity(identity_owner(expression)))
        end
        return (:op, operator_reference(expression))
    end
    method === adjoint && return (:adjoint, only(arguments))
    method === (^) && return (:power, arguments...)
    return (:call, method, arguments...)
end

function children(expression::DeviceExpr)
    expression.method === identity && return ()
    return Tuple(x for x in expression.arguments if x isa DeviceExpr)
end

"""Return unique named operator declarations in first-occurrence order."""
function expression_atoms(expression::DeviceExpr)
    atoms = DeviceExpr[]
    function visit(node)
        info = expression_node(node)
        if first(info) === :op
            any(atom -> isequal(atom, node), atoms) || push!(atoms, node)
        else
            foreach(visit, children(node))
        end
    end
    visit(expression)
    return atoms
end

"""Map physical or scoped operator references simultaneously in a native tree."""
function map_operators(f, expression::DeviceExpr)
    node = expression_node(expression)
    first(node) === :op && return operator_expression(f(node[2]))
    expression.method === identity && return expression
    arguments = map(x -> x isa DeviceExpr ? map_operators(f, x) : x, expression.arguments)
    return DeviceExpr(expression.method, arguments, expression.algebra)
end

physical_expression(expression::DeviceExpr) = map_operators(physical_ref, expression)

"""Return a written-order tree key, optionally mapping whole leaf-node tuples."""
function expression_key(expression::DeviceExpr, leafkey=identity)
    node = expression_node(expression)
    first(node) in (:val, :op, :identity) && return leafkey(node)
    return Tuple(x isa DeviceExpr ? expression_key(x, leafkey) : x for x in node)
end

"""Collect physical owners, including typed identity and zero support."""
function expression_owners(expression::DeviceExpr)
    owners = Set{Symbol}()
    function visit(node)
        info = expression_node(node)
        first(info) === :op && push!(owners, physical_ref(info[2]).owner)
        first(info) === :identity && push!(owners, info[2])
        if node.method === identity && !(only(node.arguments) isa Number)
            push!(owners, identity_owner(node))
        else
            foreach(visit, children(node))
        end
    end
    visit(expression)
    return owners
end
