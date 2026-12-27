# Symbolic evaluation belongs to envelopes; pulse and solver validation stays numerical.
_envelope_symbolic(value) = false
_envelope_symbolic(::Num) = true
_envelope_symbolic(value::Complex) = _envelope_symbolic(real(value)) || _envelope_symbolic(imag(value))
_envelope_symbolic(value::Union{Tuple,NamedTuple,AbstractArray}) = any(_envelope_symbolic,value)

function _envelope_unwrap(value::Num)
    raw = Symbolics.value(value)
    return raw isa Number ? raw : value
end
_envelope_unwrap(value) = value

function _envelope_require_finite(name,value)
    if value isa Num
        raw = _envelope_unwrap(value)
        raw isa Num || _require_finite(name,raw)
    elseif value isa Complex && _envelope_symbolic(value)
        _envelope_require_finite(name,real(value))
        _envelope_require_finite(name,imag(value))
    else
        _require_finite(name,value)
    end
    return value
end
function _envelope_require_real(name,value)
    value isa Real || throw(ArgumentError("$name must be real"))
    value isa Num && !(Symbolics.symtype(Symbolics.value(value)) <: Real) &&
        throw(ArgumentError("$name must be real"))
    return _envelope_require_finite(name,value)
end
function _envelope_require_condition(condition,message)
    condition = _envelope_unwrap(condition)
    condition isa Num && return nothing
    condition isa Bool && condition || throw(ArgumentError(message))
    return nothing
end
function _envelope_require_positive(name,value)
    value isa Num || return _require_positive_width(name,value)
    raw = _envelope_unwrap(value)
    raw isa Num || (_require_positive_width(name,raw); return value)
    _envelope_require_real(name,value)
    _envelope_require_condition(value > 0,"$name must be positive")
    return value
end
function _envelope_require_nonnegative(name,value)
    _envelope_require_real(name,value)
    _envelope_require_condition(value >= 0,"$name must be nonnegative")
    return value
end
function _envelope_require_range(name,value,lo,hi)
    _envelope_require_real(name,value)
    _envelope_require_real("$name lower bound",lo)
    _envelope_require_real("$name upper bound",hi)
    _envelope_require_condition(value >= lo,"$name must be at least $lo")
    _envelope_require_condition(value <= hi,"$name must be at most $hi")
    return value
end

_envelope_eq(a,b) = _envelope_unwrap(a) == _envelope_unwrap(b)
_envelope_and(a,b) = a & b
_envelope_or(a,b) = a | b
function _envelope_ifelse(condition,yes,no)
    condition = _envelope_unwrap(condition)
    if condition isa Bool
        value = condition ? yes : no
        return value isa Number ? value : Symbolics.wrap(value)
    end
    if yes isa Complex || no isa Complex
        return complex(Symbolics.wrap(ifelse(condition,real(yes),real(no))),
            Symbolics.wrap(ifelse(condition,imag(yes),imag(no))))
    end
    return Symbolics.wrap(ifelse(condition,yes,no))
end
_envelope_safe_divisor(value) = _envelope_ifelse(_envelope_eq(value,0),one(value),value)

function _envelope_time_add(a,b)
    x,y = _envelope_unwrap(a),_envelope_unwrap(b)
    !_envelope_symbolic(x) && !_envelope_symbolic(y) && return _checked_time_add(x,y)
    return _envelope_require_real("time sum",a+b)
end
function _envelope_time_mul(a,b)
    x,y = _envelope_unwrap(a),_envelope_unwrap(b)
    !_envelope_symbolic(x) && !_envelope_symbolic(y) && return _checked_time_mul(x,y)
    return _envelope_require_real("time product",a*b)
end
