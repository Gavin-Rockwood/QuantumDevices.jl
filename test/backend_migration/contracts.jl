# Opt-in spike; run under the audited SymbolicQuantumTheory project, not QD.
using Test
using SymbolicQuantumTheory
import Symbolics
using Symbolics: @variables, Num
using TermInterface

const SQT = SymbolicQuantumTheory

function scalar_value(expression, parameter, value)
    return Symbolics.value(Symbolics.substitute(expression, Dict(parameter => value); fold = Val(true)))
end

# Deliberately tiny graph-local interning experiment, not a production registry.
function owned_atom!(atoms, objects, context, owner, name)
    object = get!(objects, owner) do
        MapObject(context, owner)
    end
    return get!(atoms, (owner, name)) do
        morphism(name, object, object)
    end
end

@testset "SQT migration contract spike" begin
    context = MapContext(:qd_spike; linear = true, dagger = true, monoidal = true)
    a, b = MapObject(context, :a), MapObject(context, :b)
    A, B = morphism(:A, a, a), morphism(:B, b, b)
    @variables ν

    @testset "expected typed rejections" begin
        @test_throws ArgumentError A*B
        @test_throws ArgumentError A+B
        @test_throws ArgumentError substitute(A, Dict(A => B))
        @test_throws ArgumentError substitute(ν*A, Dict(A => B))
    end

    @testset "public construction and ordered traversal" begin
        full = tensor(a, b)
        embedded_A = tensor(A, identitymap(b))
        embedded_B = tensor(identitymap(a), B)
        @test domain(embedded_A) == codomain(embedded_A) == full
        @test domain(embedded_A + embedded_B) == full
        @test expand(embedded_A*embedded_B) == tensor(A, B)
        @test tensor(a, b) != tensor(b, a)
        @test MapObject(context, :a) != a
        @test morphism(:A, a, a) != A
        objects, atoms = Dict(), Dict()
        first_atom = owned_atom!(atoms, objects, context, :owner, :charge)
        @test owned_atom!(atoms, objects, context, :owner, :charge) === first_atom
        @test owned_atom!(atoms, objects, context, :other, :charge) != first_atom
        # Endpoint remapping must rebuild into a target table, not substitute.
        new_context = MapContext(:rebound; linear = true, dagger = true, monoidal = true)
        new_objects, new_atoms = Dict(), Dict()
        new_A = owned_atom!(new_atoms, new_objects, new_context, :input_a, :A)
        new_B = owned_atom!(new_atoms, new_objects, new_context, :input_b, :B)
        rebuilt = ν*tensor(new_A, new_B)
        @test domain(rebuilt) == tensor(new_objects[:input_a], new_objects[:input_b])
        @test substitute(rebuilt, Dict(ν => 2)) == 2*tensor(new_A, new_B)
        C = morphism(:C, a, a)
        @test A*C != C*A
        @test TermInterface.operation(A*C) === (*)
        @test Tuple(TermInterface.arguments(A*C)) == (A, C)
        @test Tuple(TermInterface.arguments(tensor(A, B))) == (A, B)
        @test adjoint(A*C) == adjoint(C)*adjoint(A)
        for expression in (A*C, ν*A, A+C, tensor(A, B), adjoint(A), A^2, identitymap(a))
            @test TermInterface.maketerm(QExpr, TermInterface.operation(expression),
                TermInterface.arguments(expression), nothing) == expression
        end
    end

    @testset "canonical cancellation loses discoverable declarations" begin
        for expression in (ν*A - ν*A, 0*(ν*A))
            @test expression == zeromap(a, a)
            @test domain(expression) == a
            @test isempty(terms(expression; proportional_to = A))
            @test coefficient(expression) == 0
            @test isempty(Symbolics.get_variables(coefficient(expression)))
        end
        @test A^0 == identitymap(a)
    end

    @testset "complex runtime coefficient compatibility BLOCKED" begin
        runtime_value = 1 + 2im
        native_coefficient = coefficient(adjoint(ν*A))
        @test scalar_value(native_coefficient, ν, runtime_value) == runtime_value
        # Required QD contract fails: a real Num identity may hold complex values.
        @test_broken scalar_value(native_coefficient, ν, runtime_value) == conj(runtime_value)

        # Public formal term can encode one conjugation, but adjoint does not
        # undo it: Num remains real-typed. Thus it cannot solve native adjoint.
        formal_conjugate = Num(Symbolics.term(conj, ν))
        @test scalar_value(formal_conjugate, ν, runtime_value) == conj(runtime_value)
        @test_broken scalar_value(coefficient(adjoint(formal_conjugate*A)), ν, runtime_value) == runtime_value

        # SQT supports genuinely complex Symbolics variables, at the cost of
        # replacing the single atomic Num key with real/imaginary identities.
        @variables z::Complex
        @test z isa Complex{Num}
        @test isequal(coefficient(adjoint(z*A)), conj(z))
    end

    @testset "generic typed SW applicability boundary" begin
        # No nontrivial analytic relations are asserted for these generic maps.
        decomposition = BlockDecomposition(a, x -> x)
        @test diagonalpart(A, decomposition) == A
        @test offdiagonalpart(A, decomposition) == zeromap(a, a)
        @test_throws ArgumentError BlockDecomposition(((identitymap(a)+A)/2,
            (identitymap(a)-A)/2))
    end
end

println("Julia ", VERSION, "; SQT ", pkgversion(SQT), "; Symbolics ", pkgversion(Symbolics),
    "; TermInterface ", pkgversion(TermInterface))
