"""
    Blackman(;duration)

Symmetric Blackman window with geometric half views.
Returns an Envelope with a physical reference duration and normalized shape payload.
"""
struct Blackman
    Blackman(::Val{:raw})=new()
end
function Blackman(;duration=nothing,rise=_default_rise(duration),fall=_default_fall(duration))
    return _wrap_shape(Blackman(Val(:raw)),duration,rise,fall)
end

function _shape_value(::Blackman,t)
    if _envelope_symbolic(t)
        return sinpi(t)^2*(0.36+0.64sinpi(t)^2)
    end
    return t == 0 || t == 1 ? zero(float(t)) : 0.42-0.5cospi(2t)+0.08cospi(4t)
end
