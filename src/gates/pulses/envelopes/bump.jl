"""
    Bump(width;duration,k=2,center=duration/2)

Compact support envelope with physical half-width and dimensionless sharpness k.
Returns an Envelope with a physical reference duration and normalized shape payload.
"""
struct Bump{T0,T1,T2}
    width::T0
    k::T1
    center::T2
    Bump(::Val{:raw},width,k,center)=new{typeof(width),typeof(k),typeof(center)}(width,k,center)
end
function Bump(;duration=nothing,width,k=2,center=nothing,rise=nothing,fall=nothing)
    _envelope_require_positive("duration",duration)
    center===nothing && (center=duration/2)
    _envelope_require_positive("width",width)
    _envelope_require_positive("k",k)
    _envelope_require_range("center",center,0,duration)
    return _wrap_shape(Bump(Val(:raw),width/duration,k,center/duration),duration,rise,fall)
end
Bump(x;duration=nothing,kwargs...)=Bump(;duration,width=x,kwargs...)
_physical_parameters(s::Bump,d)=(width=s.width*d,k=s.k,center=s.center*d,)
_shape_from_physical(::Bump,p,d)=Bump(;duration=d,width=p.width,k=p.k,center=p.center).shape

function _shape_value(shape::Bump, t)
    center = shape.center === nothing ? 1/2 : shape.center
    x = (t-center)/shape.width
    if _envelope_symbolic((x,shape.k))
        outside = abs(x) >= 1
        safe_x = _envelope_ifelse(outside,zero(x),x)
        denominator = _envelope_ifelse(outside,one(x),x^2-1)
        return _envelope_ifelse(outside,zero(x),exp(shape.k*safe_x^2/denominator))
    end
    abs(x) >= 1 && return zero(float(x))
    return exp(shape.k * (x^2/(x^2-1)))
end
