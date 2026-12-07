# Reconstruct a transient reference map from the actual stored eigenstates.
function input_basis_map(model)
    dimension = length(model.states)
    return reduce(+, (ket * QT.basis(dimension, index - 1)' for (index, ket) in enumerate(model.states)))
end

# Compiler fixtures deliberately decouple the supplied spectrum from their test
# expressions. Build real models through build(); production has no fixture shim.
function fixture_numerical_model(recipe,spectrum,operators,hamiltonian,owners,eigenvectors,products)
    identity = QT.qeye(length(spectrum);dims=Tuple(eigenvectors.dims[1]))
    H = QuantumDevices.compile_hamiltonian(QuantumDevices.physical_terms(hamiltonian),products,
        recipe.resolved_parameters,Set{Symbolics.Num}(),identity)
    eigensystem = QuantumDevices.untracked_eigensystem(spectrum,eigenvectors,Tuple(sort!(collect(owners))))
    return NumericalModel(recipe,H,eigensystem,Dict{OperatorRef,QT.QuantumObject}(operators),hamiltonian,owners,products)
end

# Numeric fixtures share the public general response interface.
function test_linear_map(name; input=nothing, output=nothing, gain=nothing,
    inputs=nothing, outputs=nothing, response=nothing, offset=0, kwargs...)
    if !isnothing(input) || !isnothing(output)
        isnothing(gain) && throw(ArgumentError("linear fixture needs gain"))
        return ControlMap(name, PolynomialResponse([offset,gain]); input,output,kwargs...)
    end
    size(response) == (length(outputs),length(inputs)) || throw(ArgumentError("fixture dimensions differ"))
    bias = offset isa Number ? fill(offset,length(outputs)) : offset
    return ControlMap(name, QuantumDevices._MatrixResponse(response,bias);inputs,outputs,kwargs...)
end
