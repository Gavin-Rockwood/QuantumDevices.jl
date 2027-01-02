@testset "Model recipe macro public binding" begin
    @test Symbol("@model_recipe") in names(QuantumDevices)
    @test isdefined(QuantumDevices, Symbol("@model_recipe"))
    @test !(Symbol("@recipe") in names(QuantumDevices))
    @test !isdefined(QuantumDevices, Symbol("@recipe"))
end

import SymbolicQuantumTheory as MacroSQT

const macro_expand_procedure = MacroSQT.@procedure (mode,) begin
    @step expand
end
const macro_passive_procedure = MacroSQT.@procedure (mode,) begin
    @step set_zero mode.missing_member exact=true
end

@model_recipe macro_low_levels(q) begin
    @step symbolic macro_expand_procedure dressing=false
    @step retain 0:1 dressing=false
end

@model_recipe macro_numeric_first(q) begin
    @step retain 0:1 dressing=false
    @step symbolic macro_expand_procedure dressing=false
    @step symbolic macro_expand_procedure dressing=false
end

@model_recipe macro_child_inputs(q,r) begin
    left = macro_low_levels(device,q)
    right = macro_low_levels(device,r)
    @step combine inputs=(left=left,right=right) dressing=false
end

@model_recipe macro_local_bindings(q) begin
    source = q.operators["n"]
    target = q.operators["n"]
    approximation = MacroSQT.@procedure (mode,) begin
        @step substitute original => replacement
    end
    @step symbolic approximation bindings=(original=source,replacement=target) dressing=false
end

module RecipeMacroHygiene
    using QuantumDevices: @model_recipe
    import SymbolicQuantumTheory as SQT
    const Recipe = :caller_recipe_shadow
    const Dict = :caller_dict_shadow
    const device = :caller_device_shadow
    const approximation = SQT.@procedure (mode,) begin
        @step expand
    end
    @model_recipe numeric(q) begin
        @step retain 0:1 dressing=false
    end
    @model_recipe levels(q) begin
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
    anonymous = @model_recipe (q,) begin
        @step retain 0:1 dressing=false
    end
    @test anonymous isa Recipe
    @test anonymous.inputs == (:q,)
    @test QD.recipe_equivalent(anonymous(device,q),numeric)
    together = @model_recipe (q,r) begin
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
    factory = @model_recipe (q,) begin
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
    invalid = @model_recipe (q,) begin
        @step symbolic nothing
    end
    @test_throws ArgumentError invalid(device,component)
end

@testset "Recipe macro grammar diagnostics" begin
    cases = (
        ("@model_recipe wrong begin @step retain 0:1 end","@model_recipe name"),
        ("@model_recipe repeated(q,q) begin @step retain 0:1 end","distinct"),
        ("@model_recipe reserved(device) begin @step retain 0:1 end","first factory argument"),
        ("@model_recipe empty(q) begin end","at least one"),
        ("@model_recipe assignments(q) begin x=1 end","at least one"),
        ("@model_recipe unknown(q) begin @step rotate 0:1 end","unknown recipe step"),
        ("@model_recipe missing(q) begin @step symbolic end","exactly one"),
        ("@model_recipe duplicate(q) begin @step retain 0:1 dressing=false dressing=true end","duplicate"),
        ("@model_recipe mixed(q) begin @step symbolic approximation states=0:1 end","retain"),
        ("@model_recipe mixed(q) begin @step retain 0:1 procedure=approximation end","symbolic"),
        ("@model_recipe late(q,r) begin @step retain 0:1; @step combine end","first recipe step"),
        ("@model_recipe combine_arg(q,r) begin @step combine approximation end","keyword options only"),
        ("@model_recipe unsupported(q) begin @step retain 0:1 unknown_option=true end","unsupported retain option"),
        ("@model_recipe ordered(q) begin @step symbolic approximation dressing=false another end","before"),
        ("@model_recipe statement(q) begin sin(q); @step retain 0:1 end","local assignments"),
        ("@model_recipe shadow(q) begin device=q; @step retain 0:1 end","cannot shadow"),
        ("@model_recipe shadow(q) begin q=1; @step retain 0:1 end","cannot shadow"),
        ("@model_recipe ambiguous(q) begin @step retain 0:1 inputs=(left=q,) end","unsupported retain option inputs"),
        ("@model_recipe joined(q) begin @step retain 0:1 interactions=[] end","unsupported retain option interactions"),
        ("@model_recipe joined(q) begin @step symbolic approximation; @step symbolic approximation interactions=[] end","unsupported symbolic option interactions"),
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

@model_recipe macro_function_levels(q; selection=0:1) begin
    stage = retain(q,selection;dressing=false)
    return stage
end

@model_recipe macro_function_pair(q,r; selection=0:1) begin
    left,right = retain((q,r),selection,selection)
    pair = combine(left,right)
    return retain(pair,0:1,0:0;dressing=false)
end

@model_recipe macro_function_symbolic(q; dimension=3) begin
    approximation = MacroSQT.@procedure (mode,) begin
        @step expand
    end
    stage = symbolic(q,approximation;dressing=false)
    stage = numerical(stage;dimension)
    return retain(stage,0:1;dressing=false)
end

@testset "Function recipe captures roles and materializes existing constructors" begin
    QD = QuantumDevices
    device = QuantumDevice(:function_recipe)
    q = add_component!(device,make_resonator(:function_q;frequency=4.,dimension=3))
    r = add_component!(device,make_resonator(:function_r;frequency=5.,dimension=3))
    generator_calls = Ref(0)
    for (name,generator) in collect(q.operator_generators)
        q.operator_generators[name] = dimension -> (generator_calls[] += 1;generator(dimension))
    end
    prepared = macro_function_levels(q)
    @test prepared isa PreparedRecipe
    @test !(prepared isa Recipe)
    @test prepared.recipe === macro_function_levels
    @test macro_function_levels isa Recipe
    @test macro_function_levels.name === :macro_function_levels
    @test macro_function_levels.inputs == (:q,)
    @test macro_function_levels.keywords == (:selection,)
    @test prepared.inputs == (;q)
    @test prepared.inputs.q === q
    @test prepared.arguments == (;selection=0:1)
    expected = Recipe(device,[q];states=Dict(q=>0:1),dressing=false)
    @test QD.recipe_equivalent(materialize_recipe(device,prepared),expected)
    @test QD.recipe_equivalent(macro_function_levels(device,q),expected)
    selection = [0,1]
    independent = macro_function_levels(q;selection)
    empty!(selection)
    @test materialize_recipe(device,independent).states[q.name] == [0,1]
    branches = (;left=Recipe(device,[q];states=Dict(q=>0:1)),
        right=Recipe(device,[r];states=Dict(r=>0:1)))
    expected = Recipe(Recipe(device,branches);states=[(0,0),(1,0)],dressing=false)
    actual = macro_function_pair(device,q,r)
    @test QD.recipe_equivalent(actual,expected)
    @test [input.name for input in actual.inputs[1].recipe.inputs] == [:left,:right]
    @test graph(device,macro_function_pair(q,r)) isa QD.RecipeGraph
    @test generator_calls[] == 0
    @test build(device,macro_function_pair(q,r)).H ≈ build(device,expected).H
    @test build(device,macro_function_symbolic(q;dimension=4)) isa NumericalModel
    @test derive(device,macro_function_symbolic(q)).expanded == get_hamiltonian(device,macro_function_symbolic(q))
    nested = @model_recipe (q,r) begin
        pair = combine(macro_function_levels(q),macro_function_levels(r);dressing=false)
        return retain(pair,0:1;dressing=false)
    end
    @test nested(q,r) isa PreparedRecipe
    @test nested(device,q,r) isa Recipe
end

@testset "Function recipe validates returned dependencies and numerical boundaries" begin
    device = QuantumDevice(:function_recipe_errors)
    q = add_component!(device,make_resonator(:q;frequency=4.,dimension=3))
    r = add_component!(device,make_resonator(:r;frequency=5.,dimension=3))
    overlapping = @model_recipe (q,) begin
        left = retain(q,0:1)
        return combine(left,left)
    end
    @test_throws ArgumentError overlapping(q)
    disconnected = @model_recipe (q,) begin
        unused = retain(q,0:1)
        return retain(q,0:2)
    end
    @test_throws ArgumentError disconnected(q)
    missing_role = @model_recipe (q,r) begin
        return retain(q,0:1)
    end
    @test_throws ArgumentError missing_role(q,r)
    invalid_return = @model_recipe (q,) begin
        return 1
    end
    @test_throws ArgumentError invalid_return(q)
    too_late = @model_recipe (q,) begin
        return symbolic(retain(q,0:1),macro_expand_procedure)
    end
    @test_throws ArgumentError too_late(q)
    numerical_boundary = @model_recipe (q,) begin
        return symbolic(numerical(q),macro_expand_procedure)
    end
    @test_throws ArgumentError numerical_boundary(q)
    unsupported = @model_recipe (q,) begin
        return numerical(q;representations=(:unsupported,))
    end
    @test_throws ArgumentError unsupported(q)
    @test_throws ArgumentError macroexpand(@__MODULE__,Meta.parse(
        "@model_recipe mixed(q) begin @step retain 0:1; return retain(q,0:1) end"))
end

@testset "Function recipe physical shorthand and projection defaults" begin
    device = QuantumDevice(:function_flux)
    c = add_component!(device,make_flux_tunable_transmon(:c;EC=0.25,EJmax=20.,dimension=5))
    factory = @model_recipe (c,) begin
        flux = c.flux
        return retain(c,0:1;free=(flux,),at=(flux=>0.2,),parameters=Dict(flux=>0.25),dressing=false)
    end
    prepared = factory(c)
    @test prepared.inputs.c === c
    captured = materialize_recipe(device,prepared)
    @test isequal(only(captured.free),c.variables["flux"])
    @test isequal(first(only(captured.at)),c.variables["flux"])
    @test last(only(captured.at)) == 0.2
    @test captured.overrides[c.variables["flux"]] == 0.25
    duplicate_roles = @model_recipe (q,r) begin
        return retain(q,0:1)
    end
    @test_throws ArgumentError duplicate_roles(c,c)
end

@testset "Reusable callable recipe metadata and capture" begin
    device = QuantumDevice(:callable_recipe)
    q = add_component!(device,make_resonator(:q;frequency=4.,dimension=3))
    defaults, captures = Ref(0), Ref(0)
    @model_recipe reusable(q; selection=(defaults[] += 1; 0:1), dressing) begin
        marker = (captures[] += 1)
        return retain(q,selection;dressing)
    end
    @test reusable isa RawRecipe
    @test reusable isa Recipe
    @test reusable.name === :reusable
    @test reusable.inputs === (:q,)
    @test reusable.keywords === (:selection,:dressing)
    @test keys(reusable.keyword_defaults) === (:selection,)
    @test (defaults[],captures[]) == (0,0)
    @test_throws UndefKeywordError reusable(q;selection=0:1)
    prepared = reusable(q;dressing=false)
    @test prepared.recipe === reusable
    @test prepared.inputs.q === q
    @test prepared.arguments == (;selection=0:1,dressing=false)
    @test (defaults[],captures[]) == (1,1)
    materialize_recipe(device,prepared)
    graph(device,prepared)
    sprint(show,prepared)
    sprint(show,MIME"text/plain"(),prepared)
    @test (defaults[],captures[]) == (1,1)
    @test occursin("RawRecipe(reusable",sprint(show,reusable))
    @test occursin("RawRecipe(reusable",sprint(show,MIME"text/plain"(),reusable))
    @test occursin("PreparedRecipe(reusable",sprint(show,prepared))
    for inspect in (r -> r.parameters, r -> graph(r), r -> graph(device,r),
                    r -> build(device,r), r -> materialize_recipe(device,r),
                    r -> QuantumDevices.snapshot_recipe(device,r), draft)
        error = try
            inspect(reusable)
            nothing
        catch error
            error
        end
        @test error isa ArgumentError
        @test occursin("unprepared",sprint(showerror,error))
    end
    @model_recipe reusable(q; selection=0:0) begin
        return retain(q,selection;dressing=false)
    end
    @test reusable !== prepared.recipe
    @test reusable(q).arguments.selection == 0:0
    @test prepared.arguments.selection == 0:1
    anonymous = @model_recipe (q,; selection=0:1) begin
        return retain(q,selection;dressing=false)
    end
    @test anonymous isa RawRecipe
    @test isnothing(anonymous.name)
    @test anonymous.keywords === (:selection,)
    @test anonymous(q).recipe === anonymous
    @test anonymous(device,q) isa Recipe
end

@testset "Ordered recipe component binding defers device context" begin
    device = QuantumDevice(:deferred_recipe)
    q = add_component!(device,make_resonator(:q;frequency=4.,dimension=3))
    calls = Ref(0)
    ordered = @model_recipe (q,; selection=0:1) begin
        stage_name = (calls[] += 1; Symbol(device.name,:_stage))
        @step retain selection name=stage_name dressing=false
    end
    prepared = ordered(q)
    @test prepared isa PreparedRecipe
    @test prepared.recipe === ordered
    @test prepared.inputs.q === q
    @test prepared.arguments.selection == 0:1
    @test calls[] == 0
    concrete = materialize_recipe(device,prepared)
    @test calls[] == 1
    @test concrete.name === :deferred_recipe_stage
    @test QuantumDevices.recipe_equivalent(concrete,ordered(device,q))
end
