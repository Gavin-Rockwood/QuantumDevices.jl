# Require a numerical result after substitution through the public scalar API.
symbolic_envelope_value(expression, values) = evaluate(expression,values,Dict())

@testset "Built-in envelopes trace symbolic local time by default" begin
    Symbolics.@variables envelope_time envelope_duration
    t,T = envelope_time,envelope_duration
    shapes = (
        Constant(;duration=4.), Gaussian(.6;duration=4.), GaussianZero(.6;duration=4.),
        SineSquared(;duration=4.), Cosine(;duration=4.), Blackman(;duration=4.),
        Sech(.6;duration=4.,center=1.7), Bump(1.5;duration=4.,center=1.7),
        DRAG(.6;duration=4.,beta=.2), Slepian(2.;duration=4.,samples=9),
        GaussianSquare(.4;duration=4.,ramp_time=.8), ErfSquare(.4;duration=4.,ramp_time=.8),
        GaussianSquare(.4;duration=4.,ramp_time=0.), ErfSquare(.4;duration=4.,ramp_time=0.),
        RampedFlattop(.8;duration=4.,ramp=:linear), RampedFlattop(.8;duration=4.,ramp=:smoothstep),
        RampedFlattop(.8;duration=4.), RampedFlattop(0.;duration=4.),
        RampedFlattop(.8;duration=4.,rise_time=0.), RampedFlattop(.8;duration=4.,fall_time=0.),
        InterpolatedEnvelope([0.,1.,3.,4.],[0.,1+2im,-.5,0.];duration=4.),
        EnvelopeSequence(Segment(Constant(;duration=1.)),Segment(SineSquared(;duration=3.);scale=-2im)),
        Envelope((p,u)->p.a*u+p.b*u^2,(a=2.,b=-.3);duration=4.),
    )
    for shape in shapes
        expression,stretched = shape(t),shape(t,T)
        @test expression isa Number
        for time in (0.,.2,.8,1.,1.7,2.,3.,3.2,3.8,4.)
            @test symbolic_envelope_value(expression,Dict(t=>time)) ≈ shape(time) atol=2e-12
        end
        duration = shape isa EnvelopeSequence ? 4. : 8.
        for fraction in (0.,.1,.25,.5,.75,.9,1.)
            time = duration*fraction
            @test symbolic_envelope_value(stretched,Dict(t=>time,T=>duration)) ≈ shape(time,duration) atol=2e-12
        end
    end
    @test Gaussian(.6;duration=4.)(t) isa Symbolics.Num
end

@testset "Symbolic durations, widths and DRAG quadratures" begin
    Symbolics.@variables envelope_time envelope_duration envelope_sigma envelope_beta
    t,T,σ,β = envelope_time,envelope_duration,envelope_sigma,envelope_beta
    values = Dict(T=>8.,σ=>.6,β=>.2)
    pairs = (
        (Constant(;duration=T),Constant(;duration=8.)),
        (Gaussian(σ;duration=T),Gaussian(.6;duration=8.)),
        (GaussianZero(σ;duration=T),GaussianZero(.6;duration=8.)),
        (SineSquared(;duration=T),SineSquared(;duration=8.)),
        (Cosine(;duration=T),Cosine(;duration=8.)),
        (Blackman(;duration=T),Blackman(;duration=8.)),
        (Sech(σ;duration=T,center=T/3),Sech(.6;duration=8.,center=8/3)),
        (Bump(T/4;duration=T,center=T/3),Bump(2.;duration=8.,center=8/3)),
        (DRAG(σ;duration=T,beta=β),DRAG(.6;duration=8.,beta=.2)),
        (GaussianSquare(σ;duration=T,ramp_time=T/4),GaussianSquare(.6;duration=8.,ramp_time=2.)),
        (ErfSquare(σ;duration=T,ramp_time=T/4),ErfSquare(.6;duration=8.,ramp_time=2.)),
        (RampedFlattop(T/4;duration=T),RampedFlattop(2.;duration=8.)),
        (Slepian(2.;duration=T,samples=9),Slepian(2.;duration=8.,samples=9)),
        (Envelope((p,u)->p.a*u+im*p.b*sinpi(u),(a=σ,b=β);duration=T),
         Envelope((p,u)->p.a*u+im*p.b*sinpi(u),(a=.6,b=.2);duration=8.)),
    )
    for (symbolic,numeric) in pairs
        expression = symbolic(t)
        for fraction in (0.,1/12,.125,.25,1/3,.5,7/12,.75,.875,1.)
            time = 8fraction
            @test symbolic_envelope_value(expression,merge(values,Dict(t=>time))) ≈ numeric(time) atol=2e-12
        end
    end
    drag = DRAG(σ;duration=T,beta=β)
    field = drag(t)
    in_phase = real(field)
    derivative = Symbolics.expand_derivatives(Symbolics.Differential(t)(in_phase))
    for time in (1.6,3.2,4.8,6.4)
        point = merge(values,Dict(t=>time))
        @test symbolic_envelope_value(β*derivative,point) ≈ symbolic_envelope_value(imag(field),point) atol=2e-12
        h = 1e-5
        gaussian = GaussianZero(.6;duration=8.)
        finite_difference = (gaussian(time+h)-gaussian(time-h))/(2h)
        @test symbolic_envelope_value(derivative,point) ≈ finite_difference rtol=2e-7 atol=1e-10
    end
    # DRAG retains the one-sided Gaussian slope at its exact endpoints.
    endpoint_drag = DRAG(1.6;duration=8.,beta=.2)
    for time in (0.,8.)
        point = Dict(t=>time,T=>8.,σ=>1.6,β=>.2)
        quadrature = imag(endpoint_drag(time))
        @test abs(quadrature) > .001
        @test symbolic_envelope_value(imag(field),point) ≈ quadrature atol=2e-12
        @test symbolic_envelope_value(derivative,point) ≈ quadrature/.2 atol=2e-12
    end
end

@testset "Symbolic regions, joins and sampled clocks" begin
    Symbolics.@variables envelope_time envelope_duration envelope_sigma envelope_beta
    t,T,σ,β = envelope_time,envelope_duration,envelope_sigma,envelope_beta
    values = Dict(T=>8.,σ=>.6,β=>.2)
    for (symbolic,numeric) in ((Gaussian(σ;duration=T),Gaussian(.6;duration=8.)),
                               (DRAG(σ;duration=T,beta=β,rise=(0,T/2),fall=(T/2,T)),
                                DRAG(.6;duration=8.,beta=.2,rise=(0.,4.),fall=(4.,8.))))
        for name in (:rising,:falling)
            region,reference = getproperty(symbolic,name),getproperty(numeric,name)
            @test symbolic_envelope_value(region.duration,values) == reference.duration
            expression = region(t)
            for time in (0.,.5,2.,3.5,4.)
                @test symbolic_envelope_value(expression,merge(values,Dict(t=>time))) ≈ reference(time) atol=2e-12
            end
        end
    end
    source = GaussianZero(σ;duration=T,rise=(0,T/2),fall=(T/2,T))
    numeric_source = GaussianZero(.6;duration=8.,rise=(0.,4.),fall=(4.,8.))
    flat = RampedFlattop(T/4;duration=T,ramp_up=source.rising,ramp_down=source.falling)
    numeric_flat = RampedFlattop(2.;duration=8.,ramp_up=numeric_source.rising,ramp_down=numeric_source.falling)
    for time in (0.,.5,2.,4.,6.,7.5,8.)
        @test symbolic_envelope_value(flat(t),merge(values,Dict(t=>time))) ≈ numeric_flat(time) atol=2e-12
    end
    sequence = EnvelopeSequence(Segment(Constant(;duration=T/3)),
        Segment(Constant(;duration=2T/3);scale=β+im*σ))
    reference = EnvelopeSequence(Segment(Constant(;duration=1.)),
        Segment(Constant(;duration=2.);scale=.2+.6im))
    sequence_values = Dict(T=>3.,σ=>.6,β=>.2)
    for time in (0.,prevfloat(1.),1.,nextfloat(1.),2.,3.)
        @test symbolic_envelope_value(sequence(t),merge(sequence_values,Dict(t=>time))) ≈ reference(time)
    end
    varying = EnvelopeSequence(Segment(Constant(;duration=T/3)),
        Segment(Envelope((p,u)->u;duration=2T/3);scale=-2))
    varying_reference = EnvelopeSequence(Segment(Constant(;duration=1.)),
        Segment(Envelope((p,u)->u;duration=2.);scale=-2))
    for time in (0.,prevfloat(1.),1.,nextfloat(1.),2.,3.)
        @test symbolic_envelope_value(varying(t),merge(sequence_values,Dict(t=>time))) ≈ varying_reference(time) atol=2e-12
    end
    sampled = InterpolatedEnvelope([0,T/4,T],[0.,1.,0.];duration=T)
    numeric_sampled = InterpolatedEnvelope([0.,2.,8.],[0.,1.,0.];duration=8.)
    for time in (0.,1.,2.,3.,6.,8.)
        @test symbolic_envelope_value(sampled(t),merge(values,Dict(t=>time))) ≈ numeric_sampled(time)
    end
    @test_throws ArgumentError InterpolatedEnvelope([0,σ,T],[0.,1.,0.];duration=T)
    @test_throws ArgumentError Slepian(σ;duration=T,samples=9)
end


@testset "Symbolic ramp limits and interpolated IQ samples" begin
    Symbolics.@variables envelope_time envelope_ramp envelope_sigma envelope_beta
    t,r,σ,β = envelope_time,envelope_ramp,envelope_sigma,envelope_beta
    for (symbolic,numeric) in ((RampedFlattop(r;duration=4.),RampedFlattop(0.;duration=4.)),
            (GaussianSquare(.4;duration=4.,ramp_time=r),GaussianSquare(.4;duration=4.,ramp_time=0.)),
            (ErfSquare(.4;duration=4.,ramp_time=r),ErfSquare(.4;duration=4.,ramp_time=0.)))
        expression = symbolic(t)
        for time in (0.,.1,1.,2.,3.9,4.)
            @test symbolic_envelope_value(expression,Dict(t=>time,r=>0.)) ≈ numeric(time) atol=2e-12
        end
    end
    sampled = InterpolatedEnvelope([0.,1.,4.],[0.,σ+im*β,σ];duration=4.)
    reference = InterpolatedEnvelope([0.,1.,4.],[0.,.6+.2im,.6];duration=4.)
    expression = sampled(t)
    for time in (0.,.5,1.,2.5,4.)
        @test symbolic_envelope_value(expression,Dict(t=>time,σ=>.6,β=>.2)) ≈ reference(time) atol=2e-12
    end
end

@testset "Custom ramps preserve exact symbolic joins" begin
    Symbolics.@variables envelope_time envelope_duration envelope_ramp
    t,T,r = envelope_time,envelope_duration,envelope_ramp
    custom = Envelope((p,u)->sqrt(u*(1-u));duration=1.)
    symbolic = RampedFlattop(r;duration=T,ramp_up=custom,ramp_down=custom)
    expression = symbolic(t)
    @test iszero(RampedFlattop(.4;duration=2.,ramp_up=custom,ramp_down=custom)(1.6))
    for ramp in (0.,.4), time in (0.,.4,1.6,2.)
        numeric = RampedFlattop(ramp;duration=2.,ramp_up=custom,ramp_down=custom)
        @test symbolic_envelope_value(expression,Dict(t=>time,T=>2.,r=>ramp)) ≈ numeric(time) atol=1e-12
    end
end

@testset "Concrete validation and numerical Pulse boundaries remain strict" begin
    Symbolics.@variables envelope_time envelope_duration envelope_sigma envelope_beta
    t,T,σ,β = envelope_time,envelope_duration,envelope_sigma,envelope_beta
    for bad in (0.,-1.,Inf,NaN,Symbolics.Num(-1.),Symbolics.Num(Inf))
        @test_throws ArgumentError Gaussian(σ;duration=bad)
        @test_throws ArgumentError Gaussian(bad;duration=T)
    end
    @test_throws ArgumentError DRAG(σ;duration=T,beta=Inf)
    @test_throws ArgumentError Sech(σ;duration=T,center=-1.)
    @test_throws ArgumentError Bump(σ;duration=T,k=0.)
    @test_throws ArgumentError GaussianSquare(σ;duration=T,ramp_time=-.1)
    @test_throws ArgumentError ErfSquare(σ;duration=1.,ramp_time=.6)
    @test_throws ArgumentError RampedFlattop(-.1;duration=T)
    @test_throws ArgumentError RampedFlattop(.8;duration=1.)
    @test_throws ArgumentError InterpolatedEnvelope([0.,1.,1.],[0.,1.,0.];duration=1.)
    @test_throws ArgumentError Envelope((p,u)->[u];duration=T)
    @test_throws ArgumentError Gaussian(.2;duration=1.)(t,0.)
    symbolic = DRAG(σ;duration=T,beta=β)
    @test_throws ArgumentError Pulse(symbolic)
    @test_throws ArgumentError Pulse(Gaussian(σ;duration=1.))
    @test_throws ArgumentError Pulse(Constant(;duration=1.);amplitude=β)
    @test_throws ArgumentError Pulse(Constant(;duration=1.);delay=σ)
    pulse = Pulse(DRAG(.2;duration=1.,beta=.03);amplitude=.2,delay=.1)
    for time in (0.,.1,.4,.6,1.1,1.2)
        value = pulse(time)
        @test value isa Number && !(value isa Union{Symbolics.Num,Complex{<:Symbolics.Num}})
        @test isfinite(value)
    end
end
