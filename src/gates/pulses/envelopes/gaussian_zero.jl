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
    _envelope_require_positive("duration",duration)
    _envelope_require_positive("sigma",sigma)
    return _wrap_shape(GaussianZero(Val(:raw),sigma/duration),duration,rise,fall)
end
GaussianZero(x;duration=nothing,kwargs...)=GaussianZero(;duration,sigma=x,kwargs...)
_physical_parameters(s::GaussianZero,d)=(sigma=s.sigma*d,)
_shape_from_physical(::GaussianZero,p,d)=GaussianZero(;duration=d,sigma=p.sigma).shape

# expm1 avoids cancellation when a Gaussian is much wider than the pulse.
function _zero_gaussian(sigma, t, duration)
    _envelope_symbolic((sigma,t,duration)) && return _symbolic_zero_gaussian(sigma,t,duration)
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
    _envelope_symbolic((sigma,t,duration)) && return _symbolic_zero_gaussian_derivative(sigma,t,duration)
    h = duration/(2sigma)
    denominator = -expm1(-h^2/2)
    iszero(denominator) && return 4*(1-2t/duration)/duration
    x = (t-duration/2)/sigma
    !isfinite(x) && return zero(float(t))
    return -x*exp(-x^2/2)/(sigma*denominator)
end
_shape_value(shape::GaussianZero, t) = _zero_gaussian(shape.sigma, t, 1)

function _symbolic_zero_gaussian(sigma,t,duration)
    x,h = (t-duration/2)/sigma,duration/(2sigma)
    denominator = -expm1(-h^2/2)
    h2 = _envelope_unwrap(h^2)
    if !(h2 isa Num)
        !isfinite(h2) && return exp(-x^2/2)
        iszero(_envelope_unwrap(denominator)) && return 4(t/duration)*(1-t/duration)
    end
    # The factored numerator vanishes at both endpoints without a piecewise branch.
    return exp(-x^2/2)*(-expm1(t*(t-duration)/(2sigma^2)))/denominator
end

function _symbolic_zero_gaussian_derivative(sigma,t,duration)
    x,h = (t-duration/2)/sigma,duration/(2sigma)
    denominator = -expm1(-h^2/2)
    h2 = _envelope_unwrap(h^2)
    if !(h2 isa Num)
        iszero(_envelope_unwrap(denominator)) && return 4(1-2t/duration)/duration
        if !isfinite(h2)
            finite = isfinite(x)
            safe_x = _envelope_ifelse(finite,x,zero(x))
            value = -safe_x*exp(-safe_x^2/2)/(sigma*denominator)
            return _envelope_ifelse(finite,value,zero(t))
        end
    end
    return -x*exp(-x^2/2)/(sigma*denominator)
end
