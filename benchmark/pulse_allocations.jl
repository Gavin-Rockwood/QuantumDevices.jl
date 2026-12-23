using QuantumDevices

# Store every evaluation so the measured work remains observable. Inputs and
# output storage are prepared before measuring; runtime samples prevent folding
# the callback into a compile-time constant.
Base.@noinline function evaluate_samples!(values, pulse::P, times) where {P}
    for i in eachindex(values, times)
        values[i] = pulse(times[i])
    end
    return values
end

function report_allocations(label, pulse::P, time; evaluations = 10_000) where {P}
    times = fill(time, evaluations)
    values = zeros(evaluations)
    evaluate_samples!(values, pulse, times)
    evaluate_samples!(values, pulse, times)

    bytes = @allocated evaluate_samples!(values, pulse, times)
    println(label, ": evaluations=", evaluations, " bytes=", bytes,
        " bytes/evaluation=", bytes/evaluations, " checksum=", sum(values))
    return nothing
end

function report_compiled_allocations(label, pulse, time)
    waveform = QuantumDevices._compile_waveform(pulse.recipe)
    callback = t -> waveform(nothing, t, t)
    report_allocations(label * " compiled", callback, time)
    return nothing
end

function main()
    a = Pulse(Constant(; duration = .2); amplitude = 2.)
    b = Pulse(Constant(; duration = .3); amplitude = 3.)
    c = Pulse(Constant(; duration = .3), .1; amplitude = 3.)
    flat = PulseSequence(a, b; delay = .3)
    nested = PulseSequence(a, PulseSequence(b, b); delay = .3)
    mixed = PulseSequence(a, PulseSequence(b, c); delay = .3)

    report_allocations("scalar", a, .1)
    report_allocations("flat", flat, .61)
    report_allocations("nested", nested, .81)
    report_allocations("heterogeneous nested carrier", mixed, .81)

    report_compiled_allocations("scalar", a, .1)
    report_compiled_allocations("flat", flat, .61)
    report_compiled_allocations("nested", nested, .81)
    report_compiled_allocations("heterogeneous nested carrier", mixed, .81)
    return nothing
end

main()
