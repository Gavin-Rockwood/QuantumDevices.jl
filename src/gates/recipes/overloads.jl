function pulse_tstops(gate::GateRecipe)
    return sort!(unique(vcat(Real[0,gate.duration],[t for c in gate.controls for t in pulse_tstops(c.pulse)])))
end
pulse_tstops(gate::PreparedGate) = pulse_tstops(gate.recipe)

"""Explicitly require controlled values at `0` and duration to match reference values."""
function _check_control_endpoints(gate,values;atol,rtol)
    bindings = _compile_gate_bindings(gate,values,())
    for (target,waveform) in bindings, t in (0,gate.duration)
        haskey(values,target) || throw(ArgumentError("missing physical reference for control target $target"))
        isapprox(waveform(nothing,t),values[target];atol,rtol) ||
            throw(ArgumentError("control target $target does not match its reference value at time $t"))
    end
    return true
end
"""
    check_endpoints(prepared::PreparedGate; atol=0, rtol=0)
    check_endpoints(model::NumericalModel, gate; device=nothing, atol=0, rtol=0)

Require every controlled physical value at time zero and the gate duration to
match its reference value using `isapprox` with the supplied tolerances. Return
`true` on success; throw `ArgumentError` for a missing or mismatched reference.

The cached-model form accepts a `GateRecipe` or `QuantumGate` and checks model
compatibility without rebuilding. Supply `device` to resolve registered model
names. This check does not modify controls or impose endpoint matching during
ordinary build or evolution.
"""
function check_endpoints(prepared::PreparedGate;atol=0,rtol=0)
    return _check_control_endpoints(prepared.recipe,prepared.parameters;atol,rtol)
end
function check_endpoints(model::NumericalModel,gate::GateRecipe;device=nothing,atol=0,rtol=0)
    isnothing(device) || (gate = capture_gate(device,gate))
    _,values = _reuse_gate_data(model,gate)
    return _check_control_endpoints(gate,values;atol,rtol)
end
