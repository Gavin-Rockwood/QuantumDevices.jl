"""
    InterpolatedEnvelope(times,values;duration,interpolation=:linear)

Linear real/complex samples from physical time zero to duration. Input nodes normalize
once; duration-only changes stretch nodes. Physical times/values paths rebuild atomically.
"""
struct InterpolatedEnvelope{T,V}
    times::T
    values::V
    interpolation::Symbol
    InterpolatedEnvelope(::Val{:raw},t,v,i)=new{typeof(t),typeof(v)}(t,v,i)
end
function InterpolatedEnvelope(times,values;duration=nothing,interpolation=:linear,rise=nothing,fall=nothing)
    _envelope_require_positive("duration",duration)
    length(times)==length(values)>=2 || throw(ArgumentError("Need matching samples"))
    foreach(t -> _envelope_require_real("sample time",t),times)
    foreach(value -> _envelope_require_finite("sample value",value),values)
    endpoints = map(_envelope_unwrap,(first(times),last(times),duration))
    if !_envelope_symbolic(endpoints)
        endpoints[1]==0 && endpoints[2]==endpoints[3] ||
            throw(ArgumentError("Samples must increase from zero to duration"))
    end
    nodes = Tuple(_concrete_sample_node(t/duration) for t in times)
    first(nodes)==0 && last(nodes)==1 && all(>(0),diff(collect(nodes))) ||
        throw(ArgumentError("Samples must increase from zero to duration"))
    interpolation===:linear || throw(ArgumentError("Only linear interpolation is supported"))
    return _wrap_shape(InterpolatedEnvelope(Val(:raw),nodes,Tuple(values),interpolation),duration,rise,fall)
end
_envelope_symbolic(s::InterpolatedEnvelope)=_envelope_symbolic(s.values)

function _concrete_sample_node(value)
    value isa Num && (value=_envelope_unwrap(Symbolics.simplify(value)))
    value isa Num && throw(ArgumentError(
        "Normalized interpolation nodes must be concrete; use times proportional to a symbolic duration"))
    return _require_finite_real("normalized sample time",value)
end

# A fixed grid gives a finite symbolic piecewise-linear expression without
# integer indexing or binary-search comparisons on symbolic local time.
function _symbolic_linear_samples(times,values,u)
    result = last(values)
    for i in (length(times)-1):-1:1
        value = values[i]+(values[i+1]-values[i])*(u-times[i])/(times[i+1]-times[i])
        result = _envelope_ifelse(u<times[i+1],value,result)
    end
    return _envelope_ifelse(u<=first(times),first(values),result)
end

function _shape_value(s::InterpolatedEnvelope,u)
    _envelope_symbolic(u) && return _symbolic_linear_samples(s.times,s.values,u)
    u<=0 && return first(s.values)
    u>=1 && return last(s.values)
    low,high=1,length(s.times)
    while low+1<high
        middle=(low+high)÷2
        if s.times[middle]<=u
            low=middle
        else
            high=middle
        end
    end
    i=low
    return s.values[i]+(s.values[i+1]-s.values[i])*(u-s.times[i])/(s.times[i+1]-s.times[i])
end
_shape_tstops(s::InterpolatedEnvelope)=s.times[2:end-1]
_physical_parameters(s::InterpolatedEnvelope,d)=(times=collect(s.times).*d,values=collect(s.values),interpolation=s.interpolation)
_shape_from_physical(::InterpolatedEnvelope,p,d)=InterpolatedEnvelope(p.times,p.values;duration=d,interpolation=p.interpolation).shape
