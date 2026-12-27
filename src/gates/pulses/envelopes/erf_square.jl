"""
    ErfSquare(sigma;duration,ramp_time=2sigma)

Error-function edges and a constant plateau. Both physical ramps must fit duration.
Returns an Envelope with a physical reference duration and normalized shape payload.
"""
struct ErfSquare{T0,T1}
    sigma::T0
    ramp_time::T1
    ErfSquare(::Val{:raw},sigma,ramp_time)=new{typeof(sigma),typeof(ramp_time)}(sigma,ramp_time)
end
function ErfSquare(;duration=nothing,sigma,ramp_time=2sigma,rise=nothing,fall=nothing)
    _envelope_require_positive("duration",duration)
    _envelope_require_positive("sigma",sigma)
    _envelope_require_range("ramp_time",ramp_time,0,duration/2)
    return _wrap_shape(ErfSquare(Val(:raw),sigma/duration,ramp_time/duration),duration,rise,fall)
end
ErfSquare(x;duration=nothing,kwargs...)=ErfSquare(;duration,sigma=x,kwargs...)
_physical_parameters(s::ErfSquare,d)=(sigma=s.sigma*d,ramp_time=s.ramp_time*d,)
_shape_from_physical(::ErfSquare,p,d)=ErfSquare(;duration=d,sigma=p.sigma,ramp_time=p.ramp_time).shape

_shape_tstops(s::ErfSquare)=iszero(s.ramp_time) ? () : (s.ramp_time,1-s.ramp_time)

_envelope_symbolic(s::ErfSquare)=_envelope_symbolic((s.sigma,s.ramp_time))
function _shape_value(shape::ErfSquare, t)
    r = shape.ramp_time
    if _envelope_symbolic((t,shape.sigma,r))
        distance = _envelope_ifelse(t<=.5,t,1-t)
        safe_ramp = _envelope_safe_divisor(r)
        h = safe_ramp/(2sqrt(2)*shape.sigma)
        denominator = Symbolics.wrap(erf(h))
        edge = (Symbolics.wrap(erf((distance-safe_ramp/2)/(sqrt(2)*shape.sigma)))+denominator)/
            (2*_envelope_safe_divisor(denominator))
        edge = _envelope_ifelse(denominator==0,distance/safe_ramp,edge)
        edge = _envelope_ifelse(distance<=0,zero(t),edge)
        return Symbolics.wrap(_envelope_ifelse(_envelope_or(r==0,distance>=r),one(t),edge))
    end
    iszero(r) && return one(float(t))
    r <= t <= 1-r && return one(float(t))
    distance = min(t, 1-t)
    distance <= 0 && return zero(float(t))
    distance >= r && return one(float(t))
    h = r/(2sqrt(2)*shape.sigma)
    denominator = erf(h)
    iszero(denominator) && return distance/r
    return (erf((distance-r/2)/(sqrt(2)*shape.sigma))+denominator)/(2denominator)
end
