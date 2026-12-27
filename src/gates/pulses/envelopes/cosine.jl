"""
    Cosine(;duration)

Single sine lobe on the normalized window.
Returns an Envelope with a physical reference duration and normalized shape payload.
"""
struct Cosine
    Cosine(::Val{:raw})=new()
end
function Cosine(;duration=nothing,rise=nothing,fall=nothing)
    return _wrap_shape(Cosine(Val(:raw)),duration,rise,fall)
end

function _shape_value(::Cosine,t)
    if _envelope_symbolic(t)
        return sinpi(t)
    end
    return t == 0 || t == 1 ? zero(float(t)) : sinpi(t)
end
