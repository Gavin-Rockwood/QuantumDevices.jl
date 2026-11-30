"""
    GaussianZero(sigma;duration)

Centered Gaussian with zero endpoints and unit peak.
Returns an Envelope with a physical reference duration and normalized shape payload.
"""
struct GaussianZero{T0}
    sigma::T0
    GaussianZero(::Val{:raw},sigma)=new{typeof(sigma)}(sigma)
end
function GaussianZero(;duration=nothing,sigma,rise=nothing,fall=nothing)
    _require_positive_width("duration",duration)
    _require_finite_real("sigma",sigma)
    sigma>0 || throw(ArgumentError("sigma must be positive"))
    return _wrap_shape(GaussianZero(Val(:raw),sigma/duration),duration,rise,fall)
end
GaussianZero(x;duration=nothing,kwargs...)=GaussianZero(;duration,sigma=x,kwargs...)
_physical_parameters(s::GaussianZero,d)=(sigma=s.sigma*d,)
_shape_from_physical(::GaussianZero,p,d)=GaussianZero(;duration=d,sigma=p.sigma).shape

# expm1 avoids cancellation when a Gaussian is much wider than the pulse.
function _zero_gaussian(sigma, t, duration)
    (t == 0 || t == duration) && return zero(float(t))
    x = (t-duration/2)/sigma
    h = duration/(2sigma)
    !isfinite(h^2) && return exp(-x^2/2)
    denominator = -expm1(-h^2/2)
    if iszero(denominator)
        # Limit as sigma/duration → infinity.
        u = t/duration
        return 4u*(1-u)
    end
    return exp(-x^2/2) * (-expm1((x^2-h^2)/2)) / denominator
end
function _zero_gaussian_derivative(sigma, t, duration)
    h = duration/(2sigma)
    denominator = -expm1(-h^2/2)
    iszero(denominator) && return 4*(1-2t/duration)/duration
    x = (t-duration/2)/sigma
    !isfinite(x) && return zero(float(t))
    return -x*exp(-x^2/2)/(sigma*denominator)
end
_shape_value(shape::GaussianZero, t) = _zero_gaussian(shape.sigma, t, 1)
