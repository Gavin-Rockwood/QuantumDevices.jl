recipe_tree_plain(value; width=100) =
    repr(MIME"text/plain"(),value;context=:displaysize=>(100,width))

@testset "Raw recipe trees inspect declarations without executing them" begin
    default_calls,local_calls = Ref(0),Ref(0)
    raw = @model_recipe (q,; cutoff=(default_calls[] += 1;0:0)) begin
        marker = (local_calls[] += 1)
        return retain(q,cutoff;dressing=false)
    end
    for output in (recipe_tree_plain(raw),recipe_tree_plain(raw; width=38),sprint(show,raw))
        @test occursin("RawRecipe",output)
    end
    @test occursin("retain",recipe_tree_plain(raw))
    @test occursin("cutoff",recipe_tree_plain(raw))
    @test (default_calls[],local_calls[]) == (0,0)

    device = QuantumDevice(:recipe_tree_passive)
    q = add_component!(device,make_qubit(:actual_passive_mode;frequency=4.))
    generators = Ref(0)
    for (name,generator) in collect(q.operator_generators)
        q.operator_generators[name] = dimension -> (generators[] += 1;generator(dimension))
    end
    prepared = raw(q)
    @test (default_calls[],local_calls[]) == (1,1)
    @test occursin("actual_passive_mode",recipe_tree_plain(prepared))
    @test occursin("retain",recipe_tree_plain(prepared))
    @test (default_calls[],local_calls[],generators[]) == (1,1,0)

    ordered_defaults,ordered_locals = Ref(0),Ref(0)
    ordered = @model_recipe (q,; cutoff=(ordered_defaults[] += 1;0:0)) begin
        marker = (ordered_locals[] += 1)
        @step retain cutoff dressing=false
    end
    @test occursin("retain",recipe_tree_plain(ordered))
    @test (ordered_defaults[],ordered_locals[]) == (0,0)
    deferred = ordered(q)
    @test occursin("actual_passive_mode",recipe_tree_plain(deferred))
    @test occursin("retain",recipe_tree_plain(deferred))
    @test (ordered_defaults[],ordered_locals[],generators[]) == (1,0,0)
end

@testset "Recipe trees share branches, bound inputs, and scoped free parameters" begin
    device = QuantumDevice(:recipe_tree_stages)
    q = add_component!(device,make_qubit(:readout_mode;frequency=4.))
    c = add_component!(device,make_qubit(:bus_mode;frequency=5.))
    @model_recipe recipe_tree(q,c; cutoff=0:1,anchor=4.1) begin
        @free q.ν => anchor
        left,right = retain((q,c),cutoff,cutoff;dressing=false)
        joined = combine(left,right;dressing=false)
        return retain(joined,0:0;dressing=false)
    end
    raw = recipe_tree_plain(recipe_tree)
    @test occursin("input q",raw)
    @test occursin("input c",raw)
    @test occursin("joined",raw)
    @test occursin("combine",raw)
    raw_left = only(filter(line -> occursin("left:",line),split(raw,'\n')))
    raw_right = only(filter(line -> occursin("right:",line),split(raw,'\n')))
    @test occursin("states=cutoff",raw_left)
    @test occursin("states=cutoff",raw_right)
    @test occursin("@free",raw_left)
    @test occursin("q.ν",raw_left)
    @test occursin("anchor",raw_left)
    @test !occursin("@free",raw_right)

    prepared = recipe_tree(q,c;cutoff=0:0,anchor=4.2)
    output = recipe_tree_plain(prepared)
    @test occursin("readout_mode",output)
    @test occursin("bus_mode",output)
    @test occursin(r"cutoff\s*=\s*0:0",output)
    @test occursin(r"anchor\s*=\s*4\.2",output)
    left = only(filter(line -> occursin(r"left(?::| ·)",line),split(output,'\n')))
    right = only(filter(line -> occursin(r"right(?::| ·)",line),split(output,'\n')))
    @test occursin(r"(?:states=|retain )(?:0:0|\[0\])",left)
    @test occursin(r"(?:states=|retain )(?:0:0|\[0\])",right)
    @test occursin(r"(?:@free|free:)",left)
    @test occursin("4.2",left)
    @test !occursin(r"(?:@free|free:)",right)

    baked = bake(device,prepared)
    baked_output = recipe_tree_plain(baked)
    @test occursin("readout_mode",baked_output)
    @test occursin("bus_mode",baked_output)
    @test occursin("baked",lowercase(baked_output))
    @test occursin("[baked]",baked_output)
    @test occursin("fixed:",baked_output)
    @test occursin("4.2",baked_output)
    @test occursin("combine",baked_output)
    @test occursin("joined · combine",baked_output)
    @test occursin("retain",baked_output)
    cartesian = [(i,j) for i in 0:1 for j in 0:1]
    @test QuantumDevices.recipe_tree_states(cartesian) == "0:1, 0:1 (joint)"
    sparse = [(0,0),(1,1)]
    @test QuantumDevices.recipe_tree_states(sparse) == QuantumDevices.state_description(sparse)

    for value in (recipe_tree,prepared,baked)
        compact = sprint(show,value)
        @test !occursin('\n',compact)
        @test repr(MIME"text/plain"(),value;context=:compact=>true) == compact
        wide = recipe_tree_plain(value)
        @test wide == recipe_tree_plain(value)
        connectors = [match(r"^([ │]*)([├└]──)",line) for line in split(wide,'\n')]
        prefixes = [matched.captures[1] for matched in connectors if !isnothing(matched)]
        @test length(prefixes) >= 4
        @test all(prefix -> textwidth(prefix) % 4 == 0,prefixes)
        narrow = recipe_tree_plain(value;width=38)
        @test all(line -> textwidth(line) <= 38,split(narrow,'\n'))
    end
end
