@testset "Envelope sequences and scales" begin
    one=Constant(;duration=1)
    e=EnvelopeSequence((shape=one,), (shape=one,duration=2,scale=-2), (shape=one,scale=2im), (shape=one,scale=0))
    p=Pulse(e)
    @test p.duration==5
    @test p(.99)==1 && p(1)==-2 && p(3)==2im && p(4)==0 && p(5)==0
    @test pulse_tstops(Pulse(e;delay=2))==[2,3,5,6,7]
    @test_throws ArgumentError Pulse(e;duration=6)
    @test_throws ArgumentError setpath(e,"duration",6)
    nested=EnvelopeSequence((shape=e,),)
    resized=setpath(nested,"segments/1/shape/segments/1/duration",2)
    @test resized.duration==6 && resized.segments[1].duration==6
    @test_throws ArgumentError EnvelopeSequence((shape=one,bogus=2))
    @test_throws ArgumentError EnvelopeSequence((duration=1,))
    @test_throws ArgumentError Segment(one;scale=Inf)
    @test Segment(one;duration=3).shape.duration==3
    @test setpath(Segment(one),"shape/duration",2).duration==2
    @test_throws OverflowError EnvelopeSequence(Segment(one;duration=typemax(Int)),Segment(one;duration=1))
    @test_throws OverflowError Pulse(Constant(;duration=typemax(Int));delay=1)
end
@testset "Pulse sequences and immediate-parent clocks" begin
    a=Pulse(Constant(;duration=1);delay=1,amplitude=2,offset=3)
    b=Pulse(Constant(;duration=2);delay=1,amplitude=4,offset=5)
    s=PulseSequence(a,b;offset=-1,delay=2)
    @test s.duration==5
    @test [s(t) for t=1:8]==[-1,-1,5,-1,9,9,9,-1]
    @test pulse_tstops(s)==[2,3,4,5,7]
    adjacent=PulseSequence(Pulse(Constant(;duration=1);amplitude=2),Pulse(Constant(;duration=1);amplitude=3))
    @test adjacent(1)==3 && adjacent(2)==3 && adjacent(2.01)==0
    carrier=Pulse(Constant(;duration=1),.25;delay=1,reference=:sequence)
    localcarrier=Pulse(Constant(;duration=1),.25;delay=1)
    @test PulseSequence(carrier)(1)≈0 atol=1e-14
    @test PulseSequence(localcarrier)(1)≈1
    nested=PulseSequence(Pulse(Constant(;duration=2)),PulseSequence(carrier;delay=1);delay=2)
    @test nested(6)≈0 atol=1e-14
    @test pulse_tstops(nested)==[2,4,5,6,7]
    iq=Pulse(Envelope((p,u)->1+2im;duration=4),.25;amplitude=3,offset=2)
    @test iq(0)≈5 && iq(1)≈-4
    @test_throws ArgumentError Pulse(Constant(;duration=1),1;amplitude=im)
    @test_throws ArgumentError PulseSequence()
end

@testset "Exact fractional sequence boundaries" begin
    a=Pulse(Constant(;duration=.1);amplitude=2,offset=3)
    b=Pulse(Constant(;duration=.2);amplitude=4,offset=5)
    for delay in (0.,.3,.4)
        s=PulseSequence(a,b;delay,offset=-1)
        onset=delay
        join=delay+.1
        stop=delay+(.1+.2)
        for waveform in (s,s.recipe)
            @test waveform(prevfloat(onset))==-1
            @test waveform(onset)==5
            @test waveform(prevfloat(join))==5
            @test waveform(join)==9
            @test waveform(nextfloat(join))==9
            @test waveform(prevfloat(stop))==9
            @test waveform(stop)==9
            @test waveform(nextfloat(stop))==-1
        end
        @test pulse_tstops(s)==sort!(unique([onset,join,stop]))
    end
    gap=PulseSequence(a,setpath(b,"delay",.2);offset=-1,delay=.3)
    @test gap(.3+.1)==-1
    @test gap(.3+(.1+.2))==9
    @test gap.recipe(.3+(.1+.2))==9
    nested=PulseSequence(PulseSequence(a,b;delay=.2);delay=.3,offset=-2)
    stop=nested.delay+nested.duration
    @test nested(stop)==nested.recipe(stop)==9
    @test nested(nextfloat(stop))==nested.recipe(nextfloat(stop))==-2
    @test last(pulse_tstops(nested))==stop
    @test_throws OverflowError PulseSequence(Pulse(Constant(;duration=typemax(Int))),Pulse(Constant(;duration=1)))
    @test_throws OverflowError PulseSequence(Pulse(Constant(;duration=typemax(Int)));delay=1)

    delayed=PulseSequence(
        Pulse(Constant(;duration=.4);amplitude=2),
        Pulse(Constant(;duration=.1);delay=.1,amplitude=3);
        delay=.2,
    )
    onset=.2+(.4+.1)
    @test delayed(nextfloat(onset))==delayed.recipe(nextfloat(onset))==3
    adjacent=PulseSequence(
        Pulse(Constant(;duration=.1);amplitude=2),
        Pulse(Constant(;duration=.1);amplitude=3),
    )
    nested_join=PulseSequence(adjacent;delay=.4)
    @test nested_join(prevfloat(.5))==nested_join.recipe(prevfloat(.5))==2
    @test nested_join(.5)==nested_join.recipe(.5)==3

    envelope=EnvelopeSequence(Segment(Constant(;duration=.1)),Segment(Envelope((p,u)->u;duration=.2)))
    pulse=Pulse(envelope)
    @test pulse(pulse.duration)==pulse.recipe(pulse.duration)==1.
    @test pulse(pulse.duration;parameters(pulse)...)==1.
end

@testset "Sequence joins retain declared timing precision" begin
    first=Pulse(Constant(;duration=.1f0);amplitude=2.)
    for duration in (.2f0,.2)
        second=Pulse(Constant(;duration);amplitude=3.)
        sequence=PulseSequence(first,second;delay=.4f0)
        join=Float64(.4f0+.1f0)
        @test sequence(prevfloat(join))==sequence.recipe(prevfloat(join))==2.
        @test sequence(join)==sequence.recipe(join)==3.
        @test join in pulse_tstops(sequence)
        resolved=QuantumDevices._parameter_tree(sequence.recipe)
        @test join in pulse_tstops(sequence,resolved)
    end
end

@testset "Mixed timing precision preserves child onsets" begin
    first=Pulse(Constant(;duration=.1f0);amplitude=2.)
    for delay in (0,0.0,.1f0)
        second=Pulse(Constant(;duration=.2);delay,amplitude=3.)
        sequence=PulseSequence(first,second;delay=.4f0)
        onset=iszero(delay) ? .4f0+.1f0 : .4f0+(.1f0+delay)
        expected=sort!(unique(Real[.4f0,.4f0+.1f0,onset,.4f0+sequence.duration]))
        resolved=QuantumDevices._parameter_tree(sequence.recipe)
        @test pulse_tstops(sequence)==pulse_tstops(sequence,resolved)==expected
        @test sequence(onset)==sequence.recipe(onset)==3.
        nested=PulseSequence(sequence;delay=0.0)
        @test nested(onset)==nested.recipe(onset)==3.
    end
end
