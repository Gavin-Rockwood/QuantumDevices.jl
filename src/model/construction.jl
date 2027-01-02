"""
    build(device, recipe; parameters=Dict(), dressed_threads=nothing, tracking_threads=missing)

Build a fresh construction-basis model. Operators, numerical Hamiltonians, and
exposed eigenstates share coordinates; diagonalization supplies spectra/labels
without rotating operators. Explicit selections create new bases from upstream
eigenvectors. Unary same-basis symbolic stages without selections or new
interactions share their input construction coordinates and solve only the final
Hamiltonian. A direct unselected single-component symbolic build keeps the raw
component basis, including a transmon's charge basis. Numerical selections and
combinations still solve the upstream models needed to define their bases; pure
reductions inherit their selected eigensystems. Explicit parameters override all
recipe values. These execution keywords also apply to `PreparedRecipe` inputs,
including `build(device, prepared, parameters; ...)`.
`tracking_threads=missing` inherits each node’s effective dressed worker count;
an explicit positive Int overrides tracking independently.
`dressed_threads` overrides the sample worker count for every dressed node in
this build. It must be a positive `Int`, or `nothing` to honor each recipe's
`dressing_options.thread_count`. Workers are capped by available default-pool
threads and sample count. This execution setting does not alter recipe provenance.
"""
function build(
    device::QuantumDevice,
    recipe::Union{Recipe, Symbol};
    parameters = Dict{Num, Number}(),
    dressed_threads = nothing,
    tracking_threads = missing,
)
    validate_dressed_threads(dressed_threads)
    validate_tracking_threads(tracking_threads; inherit=true)
    node,_ = prepare_node(device,recipe,parameters)
    return assemble_node(node; dressed_threads, tracking_threads)
end
build(device::QuantumDevice, recipe::Union{Recipe, Symbol}, parameters; dressed_threads=nothing, tracking_threads=missing) =
    build(device, recipe; parameters, dressed_threads, tracking_threads)

"""
Return the effective physical symbolic Hamiltonian after symbolic procedures,
without numerical construction.
Dependency and selection validation still applies; numerical `max_dimension` caps
are enforced by `build`, so oversized recipes can be inspected before refinement.
"""
function get_hamiltonian(device::QuantumDevice, recipe::Union{Recipe, Symbol})
    return derive(device,recipe).expanded
end

# A leaf keeps generated operators in their original construction coordinates.
# Reference H is assembled from the same complete-product cache used downstream.
function assemble_node(node;dressed_threads=nothing,tracking_threads=missing)
    if !isempty(projection_at(node.definition))
        return bake_stage(node; dressed_threads, tracking_threads).model
    end
    symbolic_continuation(node.definition) && return assemble_symbolic_continuation(node;dressed_threads,tracking_threads)
    node.definition isa Leaf || return assemble_composite(node;dressed_threads,tracking_threads)
    frame = construction_frame(node;dressed_threads,tracking_threads)
    identity,products = frame.identity,frame.products
    H = compile_hamiltonian(node.hamiltonian_terms,products,node.parameters,Set{Num}(),identity)
    energies,eigenvectors = diagonalize(H)
    eigensystem = leaf_eigensystem(only(node.owners),energies,eigenvectors)
    resolved = resolved_stage(node,frame.tree,frame)
    return NumericalModel(resolved,H,eigensystem,Set(node.owners))
end

function assemble_composite(node;dressed_threads=nothing,tracking_threads=missing)
    frame = construction_frame(node;dressed_threads,tracking_threads)
    models,indices = frame.models,frame.indices
    identity,products,initial = frame.identity,frame.products,frame.initial
    if isnothing(node.derivation)
        interaction = compile_hamiltonian(node.interaction_terms,products,node.parameters,Set{Num}(),identity;
            herm_check=0)
        H = hermiticity_cleanup(initial+interaction,DEFAULT_HERM_CHECK)
    else
        H = compile_hamiltonian(node.hamiltonian_terms,products,node.parameters,Set{Num}(),identity)
        interaction = H - initial
    end
    eigensystem = composite_eigensystem(node.definition,models,indices,initial,interaction,H;
        dressed_threads,tracking_threads)
    resolved = resolved_stage(node,frame.tree,frame)
    return NumericalModel(resolved,H,eigensystem,Set(node.owners))
end
