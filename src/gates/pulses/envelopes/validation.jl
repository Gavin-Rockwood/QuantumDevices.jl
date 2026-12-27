# Validate normalized records explicitly, including raw data restored from IO.
function _validate_shape(s::Union{Gaussian,GaussianZero,DRAG})
    _envelope_require_positive("normalized sigma", s.sigma)
    s isa DRAG && _envelope_require_real("normalized beta", s.beta)
    return nothing
end

function _validate_shape(s::Union{Sech,Bump})
    _envelope_require_positive("normalized width", s.width)
    _envelope_require_real("normalized center", s.center)
    _envelope_require_range("normalized center",s.center,0,1)
    s isa Bump && _envelope_require_positive("k", s.k)
    return nothing
end

function _validate_shape(s::Union{GaussianSquare,ErfSquare})
    _envelope_require_positive("normalized sigma", s.sigma)
    _envelope_require_real("normalized ramp_time", s.ramp_time)
    _envelope_require_range("normalized ramp_time",s.ramp_time,0,.5)
    return nothing
end

function _validate_shape(s::InterpolatedEnvelope)
    length(s.times) == length(s.values) >= 2 || throw(ArgumentError("Need matching samples"))
    foreach(t -> _require_finite_real("sample time",t),s.times)
    foreach(value -> _envelope_require_finite("sample value",value),s.values)
    first(s.times) == 0 && last(s.times) == 1 && all(>(0), diff(collect(s.times))) ||
        throw(ArgumentError("Invalid normalized sample nodes"))
    s.interpolation === :linear || throw(ArgumentError("Only linear interpolation is supported"))
    return nothing
end

function _validate_shape(s::RampedFlattop)
    _envelope_require_nonnegative("rise_time",s.rise_time)
    _envelope_require_nonnegative("fall_time",s.fall_time)
    _envelope_require_condition(_envelope_time_add(s.rise_time,s.fall_time) <= 1,"Ramps must fit duration")
    for source in (s.ramp_up, s.ramp_down)
        if source isa Symbol
            _ramp_source(source)
        elseif source isa NamedTuple && keys(source) == (:shape, :rise, :fall)
            _validate_shape(source.shape)
            _normalized_interval(source.rise)
            _normalized_interval(source.fall)
        else
            throw(ArgumentError("Invalid normalized ramp source"))
        end
    end
    return nothing
end

_envelope_symbolic(s::Union{Gaussian,GaussianZero}) = _envelope_symbolic(s.sigma)
_envelope_symbolic(s::DRAG) = _envelope_symbolic(s.sigma) || _envelope_symbolic(s.beta)
_envelope_symbolic(s::Sech) = _envelope_symbolic(s.width) || _envelope_symbolic(s.center)
_envelope_symbolic(s::Bump) = _envelope_symbolic(s.width) || _envelope_symbolic(s.k) || _envelope_symbolic(s.center)
