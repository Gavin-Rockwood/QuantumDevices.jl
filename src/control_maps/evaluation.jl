_evaluate_map_response(response::_SampledResponse, values) = (_table_value(response.points, response.values, only(values)),)
function _evaluate_map_response(response::_FunctionResponse, values)
    input = response.scalar ? only(values) : _MapVector(collect(values))
    result = response.callable(input, response.parameters)
    if response.scalar
        _map_real(result) || throw(ArgumentError("scalar response must return a finite real number"))
        return (result,)
    end
    result isa AbstractVector || throw(ArgumentError("plural response must return a vector"))
    all(_map_real, result) || throw(ArgumentError("response must return finite real numbers"))
    return Tuple(result)
end
function _check_map_bounds(bounds, values, label)
    isnothing(bounds) && return nothing
    all(lo <= value <= hi for ((lo, hi), value) in zip(bounds, values)) ||
        throw(DomainError(values, "outside control map $label bounds"))
    return nothing
end
"""
    map_values(map::ControlMap, values::Tuple)

Convert ordered voltages in V to absolute normalized fluxes (Phi/Phi0).
Enforce finite values, response dimensions, support and inclusive declared bounds;
values outside these bounds throw without clipping.
"""
function map_values(map::ControlMap, values::Tuple)
    length(values) == length(map.inputs) || throw(ArgumentError("map input width differs"))
    all(_map_real, values) || throw(ArgumentError("voltages must be finite real numbers"))
    _check_map_bounds(map.input_bounds, values, "input")
    result = _evaluate_map_response(map.response, values)
    length(result) == length(map.outputs) || throw(ArgumentError("response output width differs"))
    all(_map_real, result) || throw(ArgumentError("response must return finite real numbers"))
    _check_map_bounds(map.output_bounds, result, "output")
    return result
end
"""
    check_control_map(map::ControlMap, values::Tuple)

Evaluate ordered voltages with the same finite-value, support and strict bounds
checks as `map_values`, returning absolute normalized fluxes without clipping.
"""
check_control_map(map::ControlMap, values::Tuple) = map_values(map, values)
function _compile_control_map_row(map::ControlMap, row::Int, waveforms::Tuple)
    1 <= row <= length(map.outputs) || throw(ArgumentError("map output row differs"))
    length(waveforms) == length(map.inputs) || throw(ArgumentError("map waveform width differs"))
    return (p,t) -> map_values(map, Tuple(waveform(p,t) for waveform in waveforms))[row]
end
