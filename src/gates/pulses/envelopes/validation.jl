# Validate normalized records explicitly, including raw data restored from IO.
function _validate_shape(s::Union{Gaussian,GaussianZero,DRAG})
    _require_positive_width("normalized sigma", s.sigma)
    s isa DRAG && _require_finite_real("normalized beta", s.beta)
    return nothing
end

function _validate_shape(s::Union{Sech,Bump})
    _require_positive_width("normalized width", s.width)
    _require_finite_real("normalized center", s.center)
    0 <= s.center <= 1 || throw(ArgumentError("center must lie inside duration"))
    s isa Bump && _require_positive_width("k", s.k)
    return nothing
end

function _validate_shape(s::Union{GaussianSquare,ErfSquare})
    _require_positive_width("normalized sigma", s.sigma)
    _require_finite_real("normalized ramp_time", s.ramp_time)
    0 <= s.ramp_time <= .5 || throw(ArgumentError("Both ramps must fit duration"))
    return nothing
end

function _validate_shape(s::InterpolatedEnvelope)
    length(s.times) == length(s.values) >= 2 || throw(ArgumentError("Need matching samples"))
    all(t -> t isa Real && isfinite(t), s.times) && all(isfinite, s.values) ||
        throw(ArgumentError("Nonfinite samples"))
    first(s.times) == 0 && last(s.times) == 1 && all(>(0), diff(collect(s.times))) ||
        throw(ArgumentError("Invalid normalized sample nodes"))
    s.interpolation === :linear || throw(ArgumentError("Only linear interpolation is supported"))
    return nothing
end

function _validate_shape(s::RampedFlattop)
    _require_finite_real("rise_time", s.rise_time) >= 0 || throw(ArgumentError("Negative rise"))
    _require_finite_real("fall_time", s.fall_time) >= 0 || throw(ArgumentError("Negative fall"))
    _checked_time_add(s.rise_time, s.fall_time) <= 1 || throw(ArgumentError("Ramps must fit duration"))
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
