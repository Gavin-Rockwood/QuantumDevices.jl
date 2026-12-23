# Scalar accessors are assembled once; callbacks only read literal runtime keys.
_constant_accessor(x) = p -> x
function _scalar_accessor(value,path,selected;ratio=nothing,duration=nothing)
    path in selected && return p -> p[path]
    ratio === nothing && return _constant_accessor(value)
    return p -> ratio*duration(p)
end
_path_join(a,b) = isempty(a) ? string(b) : "$a/$b"
function _compiled_duration(r::PulseRecipe,base,selected)
    r.envelope isa EnvelopeSequence && return _compiled_envelope_duration(r.envelope,_path_join(base,:envelope),selected)
    return _scalar_accessor(r.duration,_path_join(base,:duration),selected)
end
function _compiled_envelope_duration(e,base,selected)
    ds=map(Tuple(enumerate(e.segments))) do (i,s)
        prefix=_path_join(base,"segments/$i")
        s.shape isa EnvelopeSequence ? _compiled_envelope_duration(s.shape,_path_join(prefix,:shape),selected) : _scalar_accessor(s.duration,_path_join(prefix,:duration),selected)
    end
    return p -> foldl(+, (f(p) for f in ds))
end
function _compiled_duration(r::PulseSequenceRecipe,base,selected)
    ds=map(Tuple(enumerate(r.pulses))) do (i,child)
        prefix=_path_join(base,"pulses/$i")
        d=_compiled_duration(child,prefix,selected)
        delay=_scalar_accessor(child.delay,_path_join(prefix,:delay),selected)
        p -> delay(p)+d(p)
    end
    return p -> foldl(+, (f(p) for f in ds))
end
function _compile_waveform(r::PulseRecipe,selected = ();base = "")
    duration = _compiled_duration(r,base,selected)
    delay = _scalar_accessor(r.delay,_path_join(base,:delay),selected)
    amplitude = _scalar_accessor(r.amplitude,_path_join(base,:amplitude),selected)
    offset = _scalar_accessor(r.offset,_path_join(base,:offset),selected)
    envelope = _compile_envelope(r.envelope,_path_join(base,:envelope),selected,duration)
    modulation = if r.carrier===nothing
        (p,z,t,s) -> z
    else
        frequency = _scalar_accessor(r.carrier.frequency,_path_join(base,"carrier/frequency"),selected)
        phase = _scalar_accessor(r.carrier.phase,_path_join(base,"carrier/phase"),selected)
        reference = r.carrier.reference
        (p,z,t,s) -> begin
            angle = 2pi*frequency(p)*(reference===:pulse ? t : s)+phase(p)
            real(z)*cos(angle)-imag(z)*sin(angle)
        end
    end
    return (p,t,sequence_time, placement = identity) -> begin
        l,d = delay(p),duration(p)
        onset, stop = placement(l), placement(l+d)
        onset<=t<=stop || return offset(p)
        local_time = t==stop ? d : clamp(t-onset,zero(d),d)
        offset(p)+amplitude(p)*modulation(p,envelope(p,local_time),local_time,sequence_time)
    end
end
function _compile_waveform(r::PulseSequenceRecipe,selected = ();base = "")
    children = map(Tuple(enumerate(r.pulses))) do (i,child)
        prefix = _path_join(base,"pulses/$i")
        (_compile_waveform(child,selected;base = prefix),_compiled_duration(child,prefix,selected),_scalar_accessor(child.delay,_path_join(prefix,:delay),selected))
    end
    duration = _compiled_duration(r,base,selected)
    delay = _scalar_accessor(r.delay,_path_join(base,:delay),selected)
    offset = _scalar_accessor(r.offset,_path_join(base,:offset),selected)
    return (p,t,s, placement = identity) -> begin
        l,d = delay(p),duration(p)
        onset, stop = placement(l), placement(l+d)
        onset<=t<=stop || return offset(p)
        local_time = t==stop ? d : clamp(t-onset,zero(d),d)
        return _compiled_sequence_value(children, p, t, local_time, 0, l, stop, placement, offset)
    end
end

# Tuple recursion keeps heterogeneous child callbacks and placements concrete.
function _compiled_sequence_value(children::Tuple, p, t, local_time, previous, delay, stop, placement, offset)
    isempty(children) && return offset(p)
    waveform, duration, child_delay = first(children)
    child_d, child_l = duration(p), child_delay(p)
    final_endpoint = length(children) == 1 && t == stop
    child_placement = x -> placement(_sequence_time_add(delay, _sequence_time_add(previous, x)))
    if _sequence_contains(t, child_placement, child_l, child_d, final_endpoint)
        return waveform(p, t, local_time, child_placement)
    end
    return _compiled_sequence_value(
        Base.tail(children), p, t, local_time, previous + (child_l + child_d),
        delay, stop, placement, offset,
    )
end
