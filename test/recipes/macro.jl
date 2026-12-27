import SymbolicQuantumTheory as MacroSQT

const macro_expand_procedure = MacroSQT.@procedure (mode,) begin
    @step expand
end
const macro_passive_procedure = MacroSQT.@procedure (mode,) begin
    @step set_zero mode.missing_member exact=true
end

@recipe macro_low_levels(q) begin
    @step symbolic macro_expand_procedure dressing=false
    @step retain 0:1 dressing=false
end

@recipe macro_numeric_first(q) begin
    @step retain 0:1 dressing=false
    @step symbolic macro_expand_procedure dressing=false
    @step symbolic macro_expand_procedure dressing=false
end

@recipe macro_child_inputs(q,r) begin
    left = macro_low_levels(device,q)
    right = macro_low_levels(device,r)
    @step combine inputs=(left=left,right=right) dressing=false
end

@recipe macro_local_bindings(q) begin
    source = q.operators["n"]
    target = q.operators["n"]
    approximation = MacroSQT.@procedure (mode,) begin
        @step substitute original => replacement
    end
    @step symbolic approximation bindings=(original=source,replacement=target) dressing=false
end

module RecipeMacroHygiene
    using QuantumDevices: @recipe
    import SymbolicQuantumTheory as SQT
    const Recipe = :caller_recipe_shadow
    const Dict = :caller_dict_shadow
    const device = :caller_device_shadow
    const approximation = SQT.@procedure (mode,) begin
        @step expand
    end
    @recipe numeric(q) begin
        @step retain 0:1 dressing=false
    end
    @recipe levels(q) begin
        stage_name = Symbol(device.name,:_levels)
        @step symbolic approximation name=stage_name dressing=false
        @step retain 0:1 dressing=false
    end
end

@testset "Recipe macro produces handwritten recipe trees" begin
    QD = QuantumDevices
    device = QuantumDevice(:recipe_macro)
    q = add_component!(device,make_resonator(:q;frequency=4.,dimension=3))
    r = add_component!(device,make_resonator(:r;frequency=5.,dimension=3))
    symbolic = Recipe(device,[q],macro_expand_procedure;dressing=false)
    expected = Recipe(symbolic;states=0:1,dressing=false)
    @test QD.recipe_equivalent(macro_low_levels(device,q),expected)
    numeric = Recipe(device,[q];states=Dict(q=>0:1),dressing=false)
    expected = Recipe(Recipe(numeric,macro_expand_procedure;dressing=false),macro_expand_procedure;dressing=false)
    @test QD.recipe_equivalent(macro_numeric_first(device,q),expected)
    branches = (left=macro_low_levels(device,q),right=macro_low_levels(device,r))
    expected = Recipe(device,[q,r];inputs=branches,dressing=false)
    @test QD.recipe_equivalent(macro_child_inputs(device,q,r),expected)
    anonymous = @recipe (q,) begin
        @step retain 0:1 dressing=false
    end
    @test anonymous isa Function
    @test QD.recipe_equivalent(anonymous(device,q),numeric)
    together = @recipe (q,r) begin
        @step retain 0:2 dressing=false
    end
    expected = Recipe(Recipe(device,[q,r]);states=0:2,dressing=false)
    @test QD.recipe_equivalent(together(device,q,r),expected)
    bound = macro_local_bindings(device,q)
    @test isequal(bound.procedure.bindings.original,q.operators["n"])
    @test isequal(bound.procedure.bindings.replacement,q.operators["n"])
    @test bound.procedure.systems == (:q,)
    foreign = RecipeMacroHygiene.levels(device,q)
    expected = Recipe(Recipe(device,[q],RecipeMacroHygiene.approximation;
        name=Symbol(device.name,:_levels),dressing=false);states=0:1,dressing=false)
    @test QD.recipe_equivalent(foreign,expected)
    @test QD.recipe_equivalent(RecipeMacroHygiene.numeric(device,q),numeric)
    @test !(Symbol("@step") in names(QD))
end

@testset "Recipe macro evaluates invocation data once and stays passive" begin
    device = QuantumDevice(:passive_macro)
    component = make_resonator(:q;frequency=4.,dimension=3)
    generator_calls = Ref(0)
    for (name,generator) in collect(component.operator_generators)
        component.operator_generators[name] = dimension -> (generator_calls[] += 1; generator(dimension))
    end
    add_component!(device,component)
    assignments,options,selections,procedures = Ref(0),Ref(0),Ref(0),Ref(0)
    factory = @recipe (q,) begin
        selection = (assignments[] += 1;0:1)
        @step retain (selections[] += 1;selection) dressing=(options[] += 1;false)
        @step symbolic (procedures[] += 1;macro_passive_procedure) dressing=false
    end
    @test (assignments[],options[],selections[],procedures[]) == (0,0,0,0)
    recipe = factory(device,component)
    @test (assignments[],options[],selections[],procedures[]) == (1,1,1,1)
    @test recipe isa Recipe
    @test isnothing(recipe.inputs[1].recipe.procedure)
    graph(device,recipe)
    @test generator_calls[] == 0
    @test (assignments[],options[],selections[],procedures[]) == (1,1,1,1)
    @test_throws ArgumentError derive(device,recipe)
    @test generator_calls[] == 0
    invalid = @recipe (q,) begin
        @step symbolic nothing
    end
    @test_throws ArgumentError invalid(device,component)
end

@testset "Recipe macro grammar diagnostics" begin
    cases = (
        ("@recipe wrong begin @step retain 0:1 end","@recipe name"),
        ("@recipe repeated(q,q) begin @step retain 0:1 end","distinct"),
        ("@recipe reserved(device) begin @step retain 0:1 end","first factory argument"),
        ("@recipe empty(q) begin end","at least one"),
        ("@recipe assignments(q) begin x=1 end","at least one"),
        ("@recipe unknown(q) begin @step rotate 0:1 end","unknown recipe step"),
        ("@recipe missing(q) begin @step symbolic end","exactly one"),
        ("@recipe duplicate(q) begin @step retain 0:1 dressing=false dressing=true end","duplicate"),
        ("@recipe mixed(q) begin @step symbolic approximation states=0:1 end","retain"),
        ("@recipe mixed(q) begin @step retain 0:1 procedure=approximation end","symbolic"),
        ("@recipe late(q,r) begin @step retain 0:1; @step combine end","first recipe step"),
        ("@recipe combine_arg(q,r) begin @step combine approximation end","keyword options only"),
        ("@recipe unsupported(q) begin @step retain 0:1 unknown_option=true end","unsupported retain option"),
        ("@recipe ordered(q) begin @step symbolic approximation dressing=false another end","before"),
        ("@recipe statement(q) begin sin(q); @step retain 0:1 end","local assignments"),
        ("@recipe shadow(q) begin device=q; @step retain 0:1 end","cannot shadow"),
        ("@recipe shadow(q) begin q=1; @step retain 0:1 end","cannot shadow"),
        ("@recipe ambiguous(q) begin @step retain 0:1 inputs=(left=q,) end","unsupported retain option inputs"),
        ("@recipe joined(q) begin @step retain 0:1 interactions=[] end","unsupported retain option interactions"),
        ("@recipe joined(q) begin @step symbolic approximation; @step symbolic approximation interactions=[] end","unsupported symbolic option interactions"),
    )
    for (source,message) in cases
        error = try
            macroexpand(@__MODULE__,Meta.parse(source))
            nothing
        catch error
            error
        end
        @test !isnothing(error)
        @test occursin(message,sprint(showerror,error))
    end
end
