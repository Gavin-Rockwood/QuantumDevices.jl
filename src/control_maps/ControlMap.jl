"""
    ControlMap(name; input, output, points, values, interpolation=:linear, extrapolation=:error, kwargs...)
    ControlMap(name, f; input, output, parameters=nothing, kwargs...)
    ControlMap(name, f; inputs, outputs, parameters=nothing, kwargs...)

Convert ordered voltages to absolute normalized flux with a sampled or pure static
response. Scalar functions receive `(x, parameters)`; plural functions receive a
read-only vector and parameters and return a vector. Bounds are inclusive and
checked on every evaluation. Parameters and numeric tables are owned copies.
Callables must have immutable captures; purity with respect to globals remains
the caller's responsibility. Saving custom callables requires an explicit IO codec.
"""
struct ControlMap{R} <: AbstractControlMap
    name::Symbol
    inputs::_MapVector{Symbol}
    outputs::_MapVector{Num}
    response::R
    input_bounds::Union{Nothing,_MapVector}
    output_bounds::Union{Nothing,_MapVector}
    derivation::Any
    metadata::Any
    input_unit::Symbol
    output_unit::Symbol
end
function _general_control_map(name, response, inputs, outputs, input_bounds, output_bounds, metadata, derivation=nothing)
    ins, outs = _map_axes(inputs, outputs)
    ib = _map_bounds(input_bounds, length(ins), "input bounds")
    ob = _map_bounds(output_bounds, length(outs), "output bounds")
    return ControlMap(name, _MapVector{Symbol}(ins), _MapVector{Num}(outs), response,
        isnothing(ib) ? nothing : _MapVector(ib), isnothing(ob) ? nothing : _MapVector(ob),
        freeze_recipe_value(derivation), freeze_recipe_value(metadata), :V, :Phi_over_Phi0)
end
function ControlMap(name::Symbol; input, output, points, values,
    interpolation=:linear, extrapolation=:error, input_bounds=nothing, output_bounds=nothing, metadata=(;), derivation=nothing)
    response = _SampledResponse(points, values; interpolation, extrapolation)
    return _general_control_map(name, response, (input,), (output,),
        isnothing(input_bounds) ? nothing : (input_bounds,),
        isnothing(output_bounds) ? nothing : (output_bounds,), metadata, derivation)
end
function ControlMap(name::Symbol, f; input=nothing, output=nothing, inputs=nothing, outputs=nothing,
    parameters=nothing, input_bounds=nothing, output_bounds=nothing, metadata=(;), derivation=nothing)
    scalar = !isnothing(input) || !isnothing(output)
    if scalar
        all(isnothing, (inputs, outputs)) || throw(ArgumentError("use scalar or plural axis keywords"))
        all(!isnothing, (input, output)) || throw(ArgumentError("scalar maps require input and output"))
        inputs, outputs = (input,), (output,)
        input_bounds = isnothing(input_bounds) ? nothing : (input_bounds,)
        output_bounds = isnothing(output_bounds) ? nothing : (output_bounds,)
    end
    all(!isnothing, (inputs, outputs)) || throw(ArgumentError("maps require inputs and outputs"))
    return _general_control_map(name, _FunctionResponse(f, parameters; scalar), inputs, outputs,
        input_bounds, output_bounds, metadata, derivation)
end
_copy_control_map(map::ControlMap) = map
_control_map_content(map::ControlMap) = (map.name, map.inputs, map.outputs,
    _response_content(map.response), map.input_bounds, map.output_bounds, _control_map_derivation_content(map.derivation), map.metadata, map.input_unit, map.output_unit)

freeze_recipe_value(map::ControlMap) = map
recipe_value_stable(::ControlMap) = true
