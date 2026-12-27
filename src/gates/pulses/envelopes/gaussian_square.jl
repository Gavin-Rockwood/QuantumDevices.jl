"""
    GaussianSquare(sigma;duration,ramp_time=2sigma)

Gaussian edges and a constant plateau. Both physical ramps must fit duration.
Returns an Envelope with a physical reference duration and normalized shape payload.
"""
struct GaussianSquare{T0,T1}
    sigma::T0
    ramp_time::T1
    GaussianSquare(::Val{:raw},sigma,ramp_time)=new{typeof(sigma),typeof(ramp_time)}(sigma,ramp_time)
end
function GaussianSquare(;duration=nothing,sigma,ramp_time=2sigma,rise=nothing,fall=nothing)
    _envelope_require_positive("duration",duration)
    _envelope_require_positive("sigma",sigma)
    _envelope_require_range("ramp_time",ramp_time,0,duration/2)
    return _wrap_shape(GaussianSquare(Val(:raw),sigma/duration,ramp_time/duration),duration,rise,fall)
end
GaussianSquare(x;duration=nothing,kwargs...)=GaussianSquare(;duration,sigma=x,kwargs...)
_physical_parameters(s::GaussianSquare,d)=(sigma=s.sigma*d,ramp_time=s.ramp_time*d,)
_shape_from_physical(::GaussianSquare,p,d)=GaussianSquare(;duration=d,sigma=p.sigma,ramp_time=p.ramp_time).shape

_shape_tstops(s::GaussianSquare)=iszero(s.ramp_time) ? () : (s.ramp_time,1-s.ramp_time)

_envelope_symbolic(s::GaussianSquare)=_envelope_symbolic((s.sigma,s.ramp_time))
function _shape_value(shape::GaussianSquare, t)
    r = shape.ramp_time
    if _envelope_symbolic((t,shape.sigma,r))
        distance = _envelope_ifelse(t<=.5,t,1-t)
        edge_distance = _envelope_ifelse(r==0,zero(t),_envelope_ifelse(distance>=r,r,distance))
        edge = _zero_gaussian(shape.sigma,edge_distance,2*_envelope_safe_divisor(r))
        plateau = _envelope_or(r==0,distance>=r)
        return _envelope_ifelse(plateau,one(t),edge)
    end
    iszero(r) && return one(float(t))
    r <= t <= 1-r && return one(float(t))
    distance = min(t, 1-t)
    distance >= r && return one(float(t))
    # Left half of a centered, baseline-subtracted Gaussian lobe.
    return _zero_gaussian(shape.sigma, distance, 2r)
end
