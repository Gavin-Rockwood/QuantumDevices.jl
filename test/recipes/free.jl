@testset "Recipe free directives capture affected projection frames" begin
    device = QuantumDevice(:free_directives)
    c = add_component!(device,make_flux_tunable_transmon(:c,.3,12.;dimension=5,flux=.12))
    r = add_component!(device,make_resonator(:r;frequency=4.,dimension=3))
    flux = c.variables["flux"]
    factory = @model_recipe (c,r; reference=.2) begin
        right = retain(r,0:1;dressing=false)
        @free c.flux => reference
        left = retain(c,0:2;dressing=false)
        joined = combine(left,right;dressing=false)
        return retain(joined,0:1;dressing=false)
    end
    prepared = factory(c,r)
    captured = materialize_recipe(device,prepared)
    @test isequal(captured.free,(flux,))
    @test isequal(captured.at,(flux=>.2,))
    joined = only(captured.inputs).recipe
    @test isequal(joined.inputs.left.recipe.free,(flux,))
    @test isequal(joined.inputs.left.recipe.at,(flux=>.2,))
    @test isempty(joined.inputs.right.recipe.free)
    left = Recipe(device,[c];states=Dict(c=>0:2),free=(flux,),at=(flux=>.2,),dressing=false)
    right = Recipe(device,[r];states=Dict(r=>0:1),dressing=false)
    expected = Recipe(Recipe(device,(;left,right);dressing=false);
        states=0:1,free=(flux,),at=(flux=>.2,),dressing=false)
    @test QuantumDevices.recipe_equivalent(captured,expected)
    @test build(bake(device,prepared);parameters=Dict(flux=>.25)).H ≈
        build(bake(device,expected);parameters=Dict(flux=>.25)).H

    unanchored = @model_recipe (c,) begin
        @free c.flux
        return retain(c,0:1;dressing=false)
    end
    @test isempty(materialize_recipe(device,unanchored(c)).at)
    anchor = Ref(.2)
    captured_reference = @model_recipe (c,) begin
        @free c.flux => anchor[]
        return retain(c,0:1;dressing=false)
    end
    snapshot = captured_reference(c)
    anchor[] = .4
    @test isequal(materialize_recipe(device,snapshot).at,(flux=>.2,))
    child = @model_recipe (c,) begin
        return retain(c,0:2;dressing=false)
    end
    parent = @model_recipe (c,) begin
        @free c.flux => .2
        input = child(c)
        return retain(input,0:1;dressing=false)
    end
    nested = parent(device,c)
    @test isequal(nested.free,(flux,))
    @test isequal(only(nested.inputs).recipe.free,(flux,))
    own_directive = @model_recipe (c,) begin
        input = unanchored(c)
        return retain(input,0:1;dressing=false)
    end
    @test isequal(only(own_directive(device,c).inputs).recipe.free,(flux,))
    @test !(Symbol("@free") in names(QuantumDevices))
end

@testset "Recipe free directives resolve interaction input inventories" begin
    device = QuantumDevice(:free_interaction)
    q = add_component!(device,make_qubit(:q;frequency=4.))
    r = add_component!(device,make_qubit(:r;frequency=5.))
    coupling = Symbolics.variable(:free_coupling)
    add_interaction!(device,Interaction(:coupling,coupling*q.operators["x"]*r.operators["x"]))
    factory = @model_recipe (q,r; g=coupling) begin
        @free g => .02
        left = retain(q,0:1;dressing=false)
        right = retain(r,0:1;dressing=false)
        joined = combine(left,right;interactions=:auto,parameters=Dict(g=>.02),dressing=false)
        return retain(joined,0:1;dressing=false)
    end
    captured = factory(device,q,r)
    @test isequal(captured.free,(coupling,))
    joined = only(captured.inputs).recipe
    @test isempty(joined.inputs.left.recipe.free)
    @test isempty(joined.inputs.right.recipe.free)
    @test length(joined.interactions) == 1

    several = @model_recipe (q,r; a=q.variables["ν"],b=r.variables["ν"],g=coupling) begin
        @free a b g
        return retain(combine(q,r;interactions=:auto),0:1;dressing=false)
    end
    # Explicit invocation values also exercise multiple references in one directive.
    actual = several(device,q,r;a=only(values(q.variables)),b=only(values(r.variables)))
    @test Set(actual.free) == Set((only(values(q.variables)),only(values(r.variables)),coupling))
end

@testset "Recipe free directive diagnostics" begin
    device = QuantumDevice(:free_errors)
    c = add_component!(device,make_flux_tunable_transmon(:c,.3,12.;dimension=5,flux=.12))
    late = @model_recipe (c,) begin
        earlier = retain(c,0:2)
        @free c.flux
        return retain(earlier,0:1)
    end
    @test_throws r"before an affected retain" late(device,c)
    child = @model_recipe (c,) begin
        return retain(c,0:2)
    end
    late_nested = @model_recipe (c,) begin
        earlier = child(c)
        @free c.flux
        return retain(earlier,0:1)
    end
    @test_throws r"before an affected retain" late_nested(device,c)
    unknown = @model_recipe (c,; absent=Symbolics.variable(:absent_free)) begin
        @free absent
        return retain(c,0:1)
    end
    @test_throws r"unknown recipe parameters" unknown(device,c)
    duplicate = @model_recipe (c,) begin
        @free c.flux
        @free c.flux => .2
        return retain(c,0:1)
    end
    @test_throws r"duplicate or conflicting" duplicate(c)
    conflict = @model_recipe (c,) begin
        @free c.flux => .2
        return retain(c,0:1;free=(c.flux,),at=(c.flux=>.3,))
    end
    @test_throws r"duplicate or conflicting" conflict(device,c)
    invalid = @model_recipe (c,) begin
        @free c.flux => nothing
        return retain(c,0:1)
    end
    @test_throws r"finite concrete real" invalid(c)
    unused = @model_recipe (c,) begin
        @free c.flux
        return numerical(c)
    end
    @test_throws r"subsequent retain" unused(device,c)
end
