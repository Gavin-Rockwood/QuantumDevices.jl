function (e::AbstractEnvelope)(t, d)
    _require_finite_real("time", t)
    return _require_finite("Envelope value", envelope_value(e, t, d))
end

(e::AbstractEnvelope)(t) = e(t, _envelope_duration(e))
envelope_tstops(::AbstractEnvelope, d) = ()
