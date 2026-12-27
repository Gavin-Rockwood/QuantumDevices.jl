@testset "Native expression records and historical schema 6" begin
    QD = QuantumDevices
    function expression_roundtrip(expression)
        writer = QD.RecordWriter()
        record = QD._encode_record(expression, writer, "expression")
        reader = QD.RecordReader(writer.recipes, writer.arrays, Dict(), Set(), Dict(), Dict())
        return QD._decode_record(record, reader, "expression"), record
    end
    p = Symbolics.variable(:portable_real)
    q = Symbolics.variable(:portable_imaginary)
    a, b = op(:left, :a), op(:right, :a)
    for expression in (a, a', a*a'*a, (a*b)^2, adjoint(a*b; auto = false),
                       val(p)+val(q), val(p)*val(q), -val(p), (p+im*q)*a + ((p+im*q)*a)',
                       QD.operator_identity(:left), val(-1), -QD.operator_identity(:left), val(1//3), val(p^2+1),
                       (a-p*QD.operator_identity(:left))^2)
        restored, record = expression_roundtrip(expression)
        @test record["tag"] == "device_expression"
        @test record["version"] == 1
        @test isequal(restored, expression)
    end
    scalar_negative, _ = expression_roundtrip(val(-1))
    typed_negative, _ = expression_roundtrip(-QD.operator_identity(:left))
    @test isempty(QD.SQT.domain(scalar_negative))
    @test !isempty(QD.SQT.domain(typed_negative))
    @test !isequal(scalar_negative, typed_negative)
    algebra = QD.SQT.QAlgebra(QD.operator_space(:left); operators = (; a))
    @test_throws ArgumentError expression_roundtrip(algebra.a)
    scoped_ref = QD.BoundOperatorRef(:source_scope, :pair, OperatorRef(:left, :a))
    scoped = QD.bound_operator(scoped_ref)
    restored, record = expression_roundtrip(scoped*scoped')
    restored_refs = collect(QD.refs(restored, :op))
    @test length(restored_refs) == 1
    @test only(restored_refs).physical == scoped_ref.physical
    @test only(restored_refs).input == :pair
    @test only(restored_refs).scope != :source_scope
    @test isequal(QD.physical_expression(restored), a*a')
    reader() = QD.RecordReader(Dict(), Dict(), Dict(), Set(), Dict(), Dict())
    for invalid in (
        merge(record, Dict("version" => 99)),
        Dict("tag" => "device_expression", "version" => 1, "kind" => "arbitrary"),
        Dict("tag" => "device_expression", "version" => 1, "kind" => "call",
             "operation" => "eval", "arguments" => Any[]),
        Dict("tag" => "device_expression", "version" => 1, "kind" => "adjoint",
             "argument" => Dict("tag" => "number", "type" => "Int64", "value" => "1")),
        Dict("tag" => "device_expression", "version" => 1, "kind" => "call",
             "operation" => "sin", "arguments" => Any[]),
    )
        @test_throws ArgumentError QD._decode_record(invalid, reader(), "invalid")
    end
    # Old scalar shifts acquire an explicit identity on the owning support.
    writer = QD.RecordWriter()
    legacy = Dict("tag" => "sym", "value" => QD._encode_record((:call, -, val(1//4), a), writer, "legacy"))
    shifted = QD._decode_record(legacy, reader(), "legacy")
    ladder = [0 1; 0 0]
    @test evaluate(shifted, Dict(), Dict(OperatorRef(:left, :a) => ladder)) == 1//4*I-ladder

    # Produced by the pre-swap writer from its captured source, then loaded in a
    # fresh baseline Julia process. Its bundle contains no numerical model.
    fixture = joinpath(@__DIR__, "../fixtures/schema6/quadratures")
    @test QD.YAML.load_file(joinpath(fixture, "device.yaml"))["schema"] == 6
    device = load_device(fixture)
    recipe = device.recipes[:quadratures]
    expression = only(recipe.interactions).expression
    scoped_refs = QD.refs(expression, :op)
    @test Set(ref.physical.owner for ref in scoped_refs) == Set((:left, :right))
    @test all(ref -> ref.scope == recipe.scope, scoped_refs)
    @test all(ref -> ref.input == ref.physical.owner, scoped_refs)
    variables = QD.refs(expression, :param)
    @test Set(string.(variables)) == Set(("legacy_iq_re", "legacy_iq_im"))
    parameters = Dict(variable => (string(variable) == "legacy_iq_re" ? 0.04 : 0.01) for variable in variables)
    left = [0 1; 0 0]
    right = [0 1 0; 0 0 sqrt(2); 0 0 0]
    left_full = kron(left, Matrix{Float64}(I, 3, 3))
    right_full = kron(Matrix{Float64}(I, 2, 2), right)
    word = left_full*right_full'
    expected = 0.04*(word+word') + 0.01im*(word-word')
    physical = QD.physical_expression(expression)
    @test evaluate(physical, parameters, Dict(OperatorRef(:left,:a)=>left_full, OperatorRef(:right,:a)=>right_full)) ≈ expected
    mktempdir() do directory
        folder = save_device(joinpath(directory, "native"), device)
        @test QD.YAML.load_file(joinpath(folder, "device.yaml"))["schema"] == 7
        reloaded = load_device(folder)
        again = only(reloaded.recipes[:quadratures].interactions).expression
        @test isequal(QD.physical_expression(again), physical)
        @test all(ref -> ref.scope == reloaded.recipes[:quadratures].scope, QD.refs(again,:op))
    end
end

@testset "Legacy complex physical slots preserve quadratures" begin
    QD = QuantumDevices
    writer = QD.RecordWriter()
    scalar_literal = QD._encode_record(val(1+2im), writer, "literal")
    pulse_payload = QD._encode_record((; amplitude = 1+2im), writer, "pulse")
    values = QD._encode_record(Dict(:drive => 0.04+0im), writer, "values")
    record = Dict("tag" => "domain", "kind" => "Component",
        "fields" => Dict("parameters" => values, "metadata" => scalar_literal, "pulse" => pulse_payload))
    unchanged_literal, unchanged_pulse = deepcopy(scalar_literal), deepcopy(pulse_payload)
    report = NamedTuple[]
    QD._migrate_legacy_physical_values!([record]; schema = 6, report)
    @test only(report).action == :normalized_real
    reader = QD.RecordReader(Dict(), Dict(), Dict(), Set(), Dict(), Dict())
    @test QD._decode_record(values, reader, "values")[:drive] === 0.04
    @test scalar_literal == unchanged_literal
    @test pulse_payload == unchanged_pulse
    nonreal = QD._encode_record(Dict(:drive => 0.04+0.01im), writer, "values")
    bad = Dict("kind" => "Component", "fields" => Dict("parameters" => nonreal))
    error = try
        QD._migrate_legacy_physical_values!([bad]; schema = 6, report = NamedTuple[])
        nothing
    catch exception
        exception
    end
    @test error isa ArgumentError
    @test occursin("drive", sprint(showerror, error))
    @test occursin("two real inputs", sprint(showerror, error))
    @test QD._decode_record(nonreal, reader, "values")[:drive] === 0.04+0.01im
end
