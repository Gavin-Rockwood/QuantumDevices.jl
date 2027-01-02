@testset "symbol identity and evaluation" begin
    p = Symbolics.variable(:ν)
    a, b = op(:a, :x), op(:b, :x)
    @test OperatorRef(:a, :x) != OperatorRef(:b, :x)
    operators = Dict(OperatorRef(:a, :x) => QT.destroy(3), OperatorRef(:b, :x) => QT.num(3))
    @test evaluate(((p) * a * b)', Dict(p=>2), operators) ≈ 2 * (QT.destroy(3) * QT.num(3))'
    @test evaluate(a^0, Dict(), operators) ≈ QT.qeye(3)
    @test_throws ArgumentError a^-1
    @test occursin("a", String(latex(a)))
end

@testset "Native expressions preserve declarations and complete words" begin
    SQT = QuantumDevices.SQT
    p = Symbolics.variable(:native_weight)
    a, b = op(:left, :a), op(:right, :a)
    @test a isa SQT.QExpr{SQT.CanonicalQuantumMechanics}
    @test Sym === QuantumDevices.DeviceExpr
    @test QuantumDevices.operator_reference(a) == OperatorRef(:left, :a)
    bound_ref = QuantumDevices.BoundOperatorRef(:scope, :input, OperatorRef(:left, :a))
    bound = QuantumDevices.bound_operator(bound_ref)
    @test QuantumDevices.operator_reference(bound) == bound_ref
    @test QuantumDevices.physical_expression(bound) == a
    @test QuantumDevices.expression_atoms(p*a*b'*a) == [a,b]
    @test QuantumDevices.terms(p*a*b'*a) == [(((OperatorRef(:left,:a),false),
        (OperatorRef(:right,:a),true),(OperatorRef(:left,:a),false)),p)]
    @test only(QuantumDevices.terms((a*b)'))[1] ==
        ((OperatorRef(:right,:a),true),(OperatorRef(:left,:a),true))
    @test only(QuantumDevices.terms((a*b)^0)) == ((),1)
    @test QuantumDevices.map_operators(ref -> OperatorRef(:renamed,ref.name), a) == op(:renamed,:a)
    @test_throws ArgumentError QuantumDevices.operator_reference(
        SQT.operator(:a, QuantumDevices.operator_space(:left)))
    @test_throws ArgumentError QuantumDevices.terms(SQT.guarded_divide(1,p)*a)
    @test isempty(QuantumDevices.terms(0*a))
end

# A direct SQT procedure is an interoperability boundary; recipe procedures are
# intentionally separate from the native representation migration.
import SymbolicQuantumTheory as ExpressionSQT
const native_exchange_procedure = ExpressionSQT.@procedure (l,r) begin
    @step expand
    @step set_zero (l.a*r.a) (l.a'*r.a') exact=true
end

@testset "Native two-resonator procedure interchange" begin
    SQT = ExpressionSQT
    for owners in ((:left,:right),(:control,:target))
        function mode(owner, dimension)
            a, n = op(owner,:a), op(owner,:n)
            space = QuantumDevices.operator_space(owner)
            algebra = SQT.QAlgebra(space; operators=(;a,n))
            ladder = Matrix(QT.destroy(dimension).data)
            return (;space,a,n,algebra,ladder,number=ladder'*ladder)
        end
        l,r = mode(owners[1],2),mode(owners[2],3)
        source = 5l.n + 5.2r.n + .04*(l.a+l.a')*(r.a+r.a')
        snapshot = deepcopy(source)
        bindings = Dict(l.a=>l.ladder,l.n=>l.number,r.a=>r.ladder,r.n=>r.number)
        full_expected = 5kron(l.number,Matrix{Float64}(I,3,3)) +
            5.2kron(Matrix{Float64}(I,2,2),r.number) +
            .04kron(l.ladder+l.ladder',r.ladder+r.ladder')
        exchange_expected = 5kron(l.number,Matrix{Float64}(I,3,3)) +
            5.2kron(Matrix{Float64}(I,2,2),r.number) +
            .04*(kron(l.ladder,r.ladder')+kron(l.ladder',r.ladder))
        @test SQT.compile(source,(l.space,r.space),bindings)() ≈ full_expected
        bound_source = SQT.substitute(source,Dict(l.a=>l.algebra.a,l.n=>l.algebra.n,
            r.a=>r.algebra.a,r.n=>r.algebra.n))
        restored = SQT.load_procedure(SQT.procedure_tree(native_exchange_procedure))
        output = first(restored(bound_source,l.algebra,r.algebra))
        @test SQT.compile(output,(l.space,r.space),bindings)() ≈ exchange_expected
        @test source == snapshot
        @test Set(QuantumDevices.physical_ref(QuantumDevices.operator_reference(atom)).owner
            for atom in QuantumDevices.expression_atoms(output)) == Set(owners)
    end
end

@testset "Native identities, zeros and scalar evaluation boundaries" begin
    QD = QuantumDevices
    a,b = op(:left,:x),op(:right,:x)
    refs = (OperatorRef(:left,:x),OperatorRef(:right,:x))
    operators = Dict(refs[1]=>QT.sigmax(),refs[2]=>QT.sigmaz())
    unit = (a*b)^0
    @test QD.expression_owners(unit) == Set((:left,:right))
    @test isempty(QD.expression_atoms(unit))
    @test first(QD.expression_node(unit)) === :call
    @test QD.map_operators(identity,unit) == unit
    @test evaluate(unit,Dict(),operators) ≈ QT.qeye(2)
    for zero in (0*(a*b),QD.SQT.simplify(0*(a*b)))
        @test QD.expression_owners(zero) == Set((:left,:right))
        @test isempty(QD.terms(zero))
        @test QD.map_operators(identity,zero) == zero
        @test evaluate(zero,Dict(),operators) ≈ 0*QT.qeye(2)
    end
    @test_throws ArgumentError evaluate(unit,Dict(),
        Dict(refs[1]=>QT.qeye(2),refs[2]=>QT.qeye(3)))
    p = Symbolics.variable(:scalar_physical_input)
    @test evaluate((1+2im)*p,Dict(p=>2.),Dict()) == 2+4im
    @test evaluate(1+2im,Dict(p=>2im),Dict()) == 1+2im
    for bad in (2im,2+0im,true,Inf)
        @test_throws ArgumentError evaluate(p+1,Dict(p=>bad),Dict())
        @test_throws ArgumentError evaluate(val(p+1),Dict(p=>bad),Dict())
    end
    n = op(:mode,:n)
    number = QT.num(4)
    @test evaluate(2*n*(n-n^0),Dict(),Dict(OperatorRef(:mode,:n)=>number)) ≈
        2*number*(number-QT.qeye(4))
    factor = (OperatorRef(:mode,:n),false)
    @test Dict(QD.terms(2*n*(n-1))) == Dict((factor,factor)=>2,(factor,)=>-2)
    @test QD.terms(2*n*(n-1)) == QD.terms(2*n*(n-n^0))
    @test evaluate(2*n*(n-1),Dict(),Dict(OperatorRef(:mode,:n)=>number)) ≈
        2*number*(number-QT.qeye(4))
end

@testset "Prepared native operator scalar overrides preserve defaults" begin
    SQT = ExpressionSQT
    p = Symbolics.variable(:prepared_operator_weight)
    n = op(:prepared_mode,:n)
    number = QT.num(4)
    expression = p*n*(n-1)
    operators = Dict(n=>number)
    defaults = Dict(p=>2.)
    prepared = SQT.prepare_numeric(expression,operators,defaults)
    @test prepared() ≈ SQT.to_numeric(expression,operators,defaults)
    @test prepared(Dict(p=>3.)) ≈ SQT.to_numeric(expression,operators,Dict(p=>3.))
    @test prepared(Dict(p=>3.)) ≈ 3*number*(number-QT.qeye(4))
    @test prepared() ≈ 2*number*(number-QT.qeye(4))
    @test defaults == Dict(p=>2.)
end
