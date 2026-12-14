# Run from the repository root: julia --startup-file=no --project=. test/backend_migration/baseline.jl
using Test, LinearAlgebra, QuantumDevices
import QuantumToolbox as QT
import Symbolics

const QD = QuantumDevices

@testset "old symbolic backend baseline" begin
    @testset "construction-space physical declarations" begin
        device = QuantumDevice(:baseline)
        components = [make_qubit(:q; frequency=4.2),
            make_resonator(:r; frequency=2.3, dimension=4),
            make_transmon(:t, .27, 12.0; ng=.19, dimension=5),
            make_flux_tunable_transmon(:f, .27, 12.0; ng=.19, d=-.17, flux=.28, dimension=5)]
        charge = Diagonal(collect(-2:2))
        jump = diagm(1=>ones(4), -1=>ones(4))
        effective_EJ = 12sqrt(cospi(.28)^2 + .17^2*sinpi(.28)^2)
        expected = [diagm([2.1, -2.1]), diagm(2.3 .* collect(0:3)),
            4*.27*(charge-.19I)^2-6jump,
            4*.27*(charge-.19I)^2-effective_EJ*jump/2]
        for (component, matrix) in zip(components, expected)
            add_component!(device, component)
            model = build(device, Leaf(component=component.name))
            @test Matrix(model.H.data) ≈ matrix atol=1e-12
            @test collect(model.spectrum) ≈ eigvals(Hermitian(matrix)) atol=1e-11
            @test size(model.H) == (component.dimension, component.dimension)
            @test all(ref.owner == component.name for ref in keys(model.operators))
            @test Set(keys(component.variables)) == Set(keys(component.parameters))
        end
        mktempdir() do folder
            path = joinpath(folder, "device")
            save_device(path, device)
            restored = load_device(path)
            for component in components
                @test build(restored, Leaf(component=component.name)).H ≈
                    build(device, Leaf(component=component.name)).H
            end
        end
    end

    @testset "ordered words and projection" begin
        a = op(:r, :a)
        ref = OperatorRef(:r, :a)
        annihilation = QT.destroy(4)
        operators = Dict(ref=>annihilation)
        @test evaluate(a*a', Dict(), operators) ≈ annihilation*annihilation'
        @test evaluate((a*a')', Dict(), operators) ≈ annihilation*annihilation'
        for power in 0:2
            @test evaluate(a^power, Dict(), operators) ≈ annihilation^power
        end
        # Retain |0>, |1>: the virtual excursion through |2> contributes 2.
        P = QD.selection(4, [1,2])
        word = ((ref,false),(ref,true))
        source = (;owners=Set([:r]), operator_products=Dict(word=>annihilation*annihilation'))
        projected = QD.projected_products([source], [P], Set{Tuple}([word]))[word]
        @test Matrix(projected.data) ≈ diagm([1.,2.])
        @test Matrix(((P'*annihilation*P)*(P'*annihilation'*P)).data) ≈ diagm([1.,0.])
        @test norm(projected-(P'*annihilation*P)*(P'*annihilation'*P)) ≈ 2
    end

    @testset "complex runtime adjoints" begin
        z = Symbolics.variable(:baseline_runtime)
        a, b = op(:r,:a), op(:r,:n)
        operators = Dict(OperatorRef(:r,:a)=>QT.destroy(3), OperatorRef(:r,:n)=>QT.num(3))
        expression = (z*a*b)'
        value = .3+.7im
        expected = conj(value)*QT.num(3)*QT.destroy(3)'
        @test evaluate(expression, Dict(z=>value), operators) ≈ expected
        lowered = QD.terms(expression)
        @test first(only(lowered)) == [(OperatorRef(:r,:n),true),(OperatorRef(:r,:a),true)]
        @test evaluate(last(only(lowered)), Dict(z=>value), Dict()) ≈ conj(value)
        # Compile the same coefficient through the runtime boundary, without a solve.
        word, coefficient = only(lowered)
        product = QT.num(3)*QT.destroy(3)'
        runtime = QD.compile_hamiltonian([(Tuple(word),coefficient)],
            Dict{Tuple,QT.QuantumObject}(Tuple(word)=>product), Dict(z=>.3), Set([z]), QT.qeye(3); herm_check=0)
        @test runtime(Dict(z=>(t->value)),0.) ≈ expected
    end

    @testset "cancellation retains syntactic declarations" begin
        parameter = Symbolics.variable(:baseline_cancel)
        a = op(:r,:a)
        expression = parameter*a
        @test QD.refs(expression-expression,:op) == Set([OperatorRef(:r,:a)])
        @test QD.refs(expression-expression,:param) == Set([parameter])
        @test length(QD.terms(expression-expression)) == 2
        @test QD.refs(0*parameter*a,:op) == Set([OperatorRef(:r,:a)])
        @test isempty(QD.refs(0*parameter*a,:param))
        @test length(QD.terms(0*parameter*a)) == 1
    end

    @testset "captured scopes, equivalent drafts and persistence" begin
        device = QuantumDevice(:scopes)
        q = add_component!(device, make_qubit(:q;frequency=4.))
        child = Recipe(device,[q];states=Dict(q=>[0,1]))
        add_interaction!(child, Interaction(:shift,.1*child.inputs.q.operators.z))
        captured = add_recipe!(device,:child,child)
        nested = Recipe(device,(inner=captured,);states=[0,1])
        add_recipe!(device,:nested,nested)
        trial = draft(captured)
        @test trial.scope != captured.scope
        @test only(QD.refs(trial.interactions[1].expression,:op)).scope == trial.scope
        @test QD.recipe_equivalent(captured,trial)
        @test QD.recipe_hash(captured) == QD.recipe_hash(trial)
        reference = build(device,:nested)
        @test collect(reference.spectrum) ≈ [-2.1,2.1]
        child.overrides[q.variables["ν"]] = 9.
        @test build(device,:nested).H ≈ reference.H
        mktempdir() do folder
            path = joinpath(folder,"device")
            save_device(path,device)
            restored = load_device(path)
            @test QD.recipe_hash(restored.recipes[:nested]) == QD.recipe_hash(device.recipes[:nested])
            @test build(restored,:nested).H ≈ reference.H
            @test build(restored,:nested).spectrum ≈ reference.spectrum
        end
    end
end
