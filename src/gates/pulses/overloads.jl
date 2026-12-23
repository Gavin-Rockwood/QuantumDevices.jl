function _pulse_value(p::PulseRecipe, t, sequence_time, placement = identity)
    onset, stop = placement(p.delay), placement(p.delay+p.duration)
    onset<=t<=stop || return p.offset
    local_time = t==stop ? p.duration : clamp(t-onset,zero(p.duration),p.duration)
    return _require_finite(
        "Pulse value",
        p.offset+p.amplitude*_modulate(
            p.carrier,
            p.envelope(local_time, p.duration),
            local_time,
            sequence_time,
        ),
    )
end
function _pulse_value(p::PulseSequenceRecipe, t, sequence_time, placement = identity)
    onset, stop = placement(p.delay), placement(p.delay+p.duration)
    onset<=t<=stop || return p.offset
    local_time = t==stop ? p.duration : clamp(t-onset,zero(p.duration),p.duration)
    previous = 0
    for (i, child) in enumerate(p.pulses)
        final_endpoint = i==length(p.pulses) && t==stop
        child_placement = let previous = previous
            x -> placement(_sequence_time_add(p.delay,_sequence_time_add(previous,x)))
        end
        if _sequence_contains(t, child_placement, child.delay, child.duration, final_endpoint)
            return _pulse_value(child, t, local_time, child_placement)
        end
        previous += child.delay+child.duration
    end
    return p.offset
end
function (p::AbstractPulseRecipe)(t::Real)
    _require_finite_real("time", t)
    return _pulse_value(p, t, t)
end
function _pulse_leaf_stops(p::PulseRecipe, endpoints)
    return sort!(unique(vcat(endpoints, p.delay .+ _validated_envelope_tstops(p.envelope, p.duration))))
end
"""
    pulse_tstops(control)

Return sorted unique physical control boundaries, joins and interpolation knots,
including delay and nested sequence placement. Supply these times to an integrator.
"""
pulse_tstops(p::PulseRecipe) = _pulse_leaf_stops(p, [p.delay, p.delay+p.duration])
_sequence_child_stops(p::PulseRecipe) = _pulse_leaf_stops(p, Real[p.delay, p.delay+p.duration])
_sequence_child_stops(p::PulseSequenceRecipe) = pulse_tstops(p)
function pulse_tstops(p::PulseSequenceRecipe)
    result = Real[p.delay, p.delay+p.duration]
    start = 0
    for child in p.pulses
        append!(result, [_checked_sequence_time_add(p.delay,_checked_sequence_time_add(start,t)) for t in _sequence_child_stops(child)])
        start = _checked_time_add(start,_checked_time_add(child.delay,child.duration))
    end
    return sort!(unique(result))
end

function _validate_pulse_offset(offset)
    offset isa Num && throw(ArgumentError("pulse offsets must be numerical; use Control(...; relative=true) for the captured target baseline, or supply another baseline numerically"))
    return _require_finite("offset", offset)
end

_pulse_value(p::Pulse,t,s) = _pulse_value(p.recipe,t,s)
pulse_tstops(p::Pulse) = pulse_tstops(p.recipe)
function (p::Pulse)(t::Real;kwargs...)
    return getfield(p,:f)(t;kwargs...)
end
"""Return the physical waveform duration, excluding its outer delay."""
pulse_duration(p::Union{Pulse,AbstractPulseRecipe}) = p.duration
