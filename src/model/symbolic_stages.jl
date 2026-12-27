# Generate a stage's coordinates without diagonalizing its Hamiltonian.
# Numerical selections and genuine combinations still solve their child models.
function construction_frame(node;dressed_threads=nothing,tracking_threads=missing)
    if node.definition isa Leaf
        dimension = node.dimension
        generated = Dict(ref=>generator(dimension) for (ref,generator) in node.generators)
        all(operator -> operator isa QuantumObject,values(generated)) ||
            throw(ArgumentError("generators must return QuantumObjects"))
        identity = qeye(dimension)
        all(operator -> size(operator) == (dimension,dimension) && operator.dimensions == identity.dimensions,
            values(generated)) || throw(DimensionMismatch(
                "generators must return square $dimension-state operators with matching QuantumToolbox dimensions"))
        products = leaf_products(generated,node.required_products,dimension)
        operators = Dict{OperatorRef,QuantumObject}(ref=>products[((ref,false),)] for ref in node.public_operators)
        return (;kind=:leaf,identity,products,operators,initial=nothing,
            models=NumericalModel[],indices=Vector{Int}[],tree=Pair{Symbol,ResolvedRecipe}[])
    end
    models = [assemble_node(child;dressed_threads,tracking_threads) for child in node.children]
    indices,projectors = selected_inputs(node,models)
    identities = qeye.(length.(indices))
    identity = ktensor(identities)
    products = projected_products(models,projectors,node.required_products)
    initial = 0*identity
    for j in eachindex(models)
        initial += ktensor([k == j ? spectrum_operator(models[j].spectrum[indices[j]]) : identities[k]
            for k in eachindex(models)])
    end
    operators = Dict{OperatorRef,QuantumObject}(ref=>products[((ref,false),)] for ref in node.public_operators)
    tree = [alias=>model.recipe for (alias,model) in zip(node.aliases,models)]
    return (;kind=:composite,identity,products,operators,initial,models,indices,tree)
end

function resolved_stage(node, inputs, frame)
    return ResolvedRecipe(node.definition,copy(node.parameters),inputs;derivation=node.derivation,
        hamiltonian=node.hamiltonian,operators=frame.operators,operator_products=frame.products)
end

# Same-basis unary stages share their anchor's assignments. Intermediate formulas
# remain captured and replayable, but only the final Hamiltonian is solved.
function assemble_symbolic_continuation(node;dressed_threads=nothing,tracking_threads=missing)
    chain = BuildNode[]
    anchor = node
    while symbolic_continuation(anchor.definition)
        push!(chain,anchor)
        anchor = only(anchor.children)
    end
    frame = construction_frame(anchor;dressed_threads,tracking_threads)
    resolved = resolved_stage(anchor,frame.tree,frame)
    for stage in reverse(chain)
        resolved = resolved_stage(stage,[only(stage.aliases)=>resolved],frame)
    end
    H = compile_hamiltonian(node.hamiltonian_terms,frame.products,node.parameters,Set{Num}(),frame.identity)
    eigensystem = if frame.kind === :leaf
        energies,rotation = diagonalize(H)
        node.definition.dressing ? leaf_eigensystem(only(node.owners),energies,rotation) :
            untracked_eigensystem(energies,rotation,Tuple(node.owners))
    else
        composite_eigensystem(node.definition,frame.models,frame.indices,
            frame.initial,H-frame.initial,H;dressed_threads,tracking_threads)
    end
    return NumericalModel(resolved,H,eigensystem,Set(node.owners))
end
