import SymbolicQuantumTheory

@testset "baked ambiguity phase summaries" begin
    device = QuantumDevice(:ambiguity_display)
    a = add_component!(device, make_qubit(:a; frequency=4.))
    b = add_component!(device, make_qubit(:b; frequency=5.))
    model = build(device, Recipe(device, [a,b]))
    source = model.eigensystem.tracking
    clear = LabelDiagnostic(1., 0., false, false)
    warning = LabelDiagnostic(.4, log(.4), true, false)
    phases = [(baking=warning,evaluation=warning),
        (baking=warning,evaluation=clear),
        (baking=clear,evaluation=warning),
        (baking=clear,evaluation=clear)]
    diagnostics = [warning, warning, warning, clear]
    function phase_model(rows, diagnostics=diagnostics)
        accuracy = merge(getfield(source, :_accuracy), (; phases=rows))
        tracking = TrackingResult(source.keys, source.saved_steps, source.total_steps,
            getfield(source,:_states), getfield(source,:_other), getfield(source,:_indices),
            accuracy, diagnostics)
        eigensystem = QuantumDevices.DressedStates(tracking, model.eigensystem.components)
        return NumericalModel(model.recipe, model.H, eigensystem, model.owners)
    end
    split = phase_model(phases)
    plain(x) = repr(MIME"text/plain"(), x; context=:displaysize=>(100,160))
    output = plain(split)
    @test occursin("4 labels, 3 ambiguous", output)
    @test occursin("baking 2 · evaluation 2 (counts may overlap)", output)
    @test QuantumDevices.phase_counts(split.labeling) == (baking=2,evaluation=2)
    @test output == plain(split)
    @test phases[1].baking === warning
    @test !occursin("ambiguity by phase", sprint(show, split))
    @test !occursin("ambiguity by phase", plain(model))
    @test isnothing(QuantumDevices.phase_counts(model.labeling))
    cached = phase_model([(baking=row.baking,evaluation=nothing) for row in phases])
    @test occursin("baking 2 · evaluation absent", plain(cached))
    @test QuantumDevices.phase_counts(cached.labeling) == (baking=2,evaluation=nothing)
    no_warnings = phase_model(fill((baking=clear,evaluation=clear),4), fill(clear,4))
    @test occursin("baking 0 · evaluation 0", plain(no_warnings))
    untracked = build(device, Recipe(device,[a,b]; dressing=false))
    @test isnothing(QuantumDevices.phase_counts(untracked.eigensystem.tracking))
    @test occursin("labeling: unavailable", plain(untracked))
    @test !occursin("ambiguity by phase", plain(untracked))
end

const baked_display_procedure = SymbolicQuantumTheory.@procedure (mode,) begin
    @step expand
end

@testset "baked recipe summaries and projection references" begin
    calls = Ref(0)
    device = QuantumDevice(:baked_display)
    zeta, alpha = Symbolics.variable(:zeta), Symbolics.variable(:alpha)
    function counted_component(name, variable, value)
        generators = Dict(OperatorRef(name,:z)=>(dim -> (calls[] += 1; QT.sigmaz())))
        return Component(name, (frequency=variable,), Dict(variable=>value), generators,
            variable*op(name,:z), "custom", nothing, (;); dimension=2)
    end
    left = add_component!(device, counted_component(:zleft, zeta, 1.2))
    right = add_component!(device, counted_component(:aright, alpha, 2.3))
    left_recipe = Recipe(device,[left];states=Dict(left=>0:1),free=(zeta,),at=(zeta=>1.1,))
    right_recipe = Recipe(device,[right];states=Dict(right=>0:1),free=(alpha,))
    combined = Recipe((zleft=left_recipe,aright=right_recipe))
    baked = bake(device, combined; parameters=Dict(zeta=>1.4,alpha=>2.5))
    reference_calls = calls[]
    plain(x; width=80) = repr(MIME"text/plain"(),x; context=:displaysize=>(100,width))
    expected = "BakedRecipe(components=[zleft, aright], dimension=4, free=[alpha, zeta])"
    @test sprint(show,baked) == expected
    @test sprint(print,baked) == expected
    @test repr(baked) == expected
    @test summary(baked) == expected
    @test repr(MIME"text/plain"(),baked; context=:compact=>true) == expected
    output = plain(baked)
    @test occursin("Free parameter defaults: alpha = 2.5, zeta = 1.4",output)
    @test occursin("target · combine (2 × 2 → 4)",output)
    @test occursin("├── zleft · retain 0:1 (2 → 2) · fixed: zeta = 1.1",output)
    @test occursin("└── aright · retain 0:1 (2 → 2) · fixed: alpha = 2.5",output)
    @test length(split(output,'\n')) == 8
    @test !occursin("BakedBranch",output)
    @test !occursin("NumericalEvaluator",output)
    @test !occursin("QuantumObject",output)
    @test occursin("[baked]",output)
    narrow = plain(baked; width=38)
    @test all(textwidth(line)<=38 for line in split(narrow,'\n'))
    @test output == plain(baked)
    @test baked.parameters[zeta] == 1.4
    @test baked.branch.children[1].frame.models[1].parameters[zeta] == 1.1
    @test calls[] == reference_calls

    adaptive = bake(device, Recipe(combined; states=0:1))
    @test occursin("target · retain 0:1 (4 → 2) · adaptive: alpha, zeta",plain(adaptive))
    @test occursin("[adaptive]",plain(adaptive))
    @test occursin("└── upstream · combine",plain(adaptive))
    fixed = bake(device, Recipe(combined; states=0:1,free=(zeta,alpha),at=(alpha=>2.7,)))
    @test occursin("target · retain 0:1 (4 → 2) · fixed: alpha = 2.7, zeta = 1.2",plain(fixed))
    @test !occursin("adaptive:",plain(fixed))
    local_retain = bake(device, Recipe(device,[left];states=Dict(left=>[0]),free=(zeta,)))
    @test occursin("target · retain [0] (2 → 1) · fixed: zeta = 1.2",plain(local_retain))

    leaf = bake(device, Leaf(component=:zleft))
    @test occursin("free=[]",repr(leaf))
    @test occursin("Free parameter defaults: none",plain(leaf))
    @test occursin("target · zleft (2)",plain(leaf))
    no_free = bake(device, Recipe(device,[left]; states=Dict(left=>[0])))
    @test occursin("dimension: 1",plain(no_free))
    @test !occursin("fixed:",plain(no_free))
    symbolic = bake(device, Recipe(combined,baked_display_procedure; systems=(:zleft,)))
    symbolic_calls = calls[]
    @test occursin("target · derive (4 → 4)",plain(symbolic))
    @test occursin("fixed:",plain(symbolic))
    @test calls[] == symbolic_calls
end

@testset "mathematics displays" begin
    p=Symbolics.variable(:q1_flux)
    x,y,z=op(:q1,:charge),op(:q2,:charge),op(:q3,:charge)
    text(s)=QuantumDevices.render_expression(s,false)
    tex(s)=s isa Union{QuantumDevices.Sym,Number} ? String(latex(s)) : repr(MIME"text/latex"(),s)
    @test text(x-(y-z)) == "q1.charge - (q2.charge - q3.charge)"
    @test text((x*y)^2) == "q1.charge * q2.charge * q1.charge * q2.charge"
    @test text((x*y)') == "q2.charge′ * q1.charge′"
    @test occursin("\\frac",tex((1//2)*x))
    @test occursin("\\dagger",tex((x*y)'))
    @test occursin("\\sqrt",tex(sqrt((p))))
    @test occursin("cospi",tex(cospi(p)))
    @test occursin("sinpi",tex(sinpi(p)))
    @test occursin("flux",tex(p))
    @test !occursin(" = ",tex(p))
    @test occursin("\\frac{1}{2}",tex(val(1//2)))
    @test !occursin("//",tex(val(1//2)))
    @test occursin("\\mathrm{i}",tex((1+2im)*x))
    @test text((val(-2))^2) == "-2 * -2"
    @test occursin("custom",tex(Symbolics.variable(Symbol("custom_%"))))
    @test occursin("custom",tex(Symbolics.variable(Symbol(raw"custom$dollar"))))
    @test occursin("full\\_owner",tex(op(:full_owner,:jump)))
    @test occursin("\\hat{J}",tex(op(:q,:jump)))
    @test tex(x*y) != tex(y*x)
    @test occursin("custom\\_label",String(latex((p);labels=Dict(p=>"custom_label"))))
    @test occursin("\\Phi",String(latex((p);labels=Dict(p=>LaTeXStrings.L"\Phi"))))
    @test_throws ArgumentError latex((p);labels=Dict(:q1_flux=>"bad"))
    a=QuantumDevices.BoundOperatorRef(:scope1,:left,OperatorRef(:q1,:charge))
    b=QuantumDevices.BoundOperatorRef(:scope2,:right,OperatorRef(:q1,:charge))
    @test tex(a) != tex(b)
    @test !occursin("scope1",tex(a))
    fallback=String(latex(a;labels=Dict(a.physical=>LaTeXStrings.L"Q")))
    @test occursin("Q",fallback) && occursin("left",fallback)
    same=QuantumDevices.BoundOperatorRef(:scope3,:q1,OperatorRef(:q1,:charge))
    grouped=QuantumDevices.BoundOperatorRef(:scope4,:pair,OperatorRef(:q1,:charge))
    @test tex(same) == tex(same.physical)
    @test occursin("pair",tex(grouped)) && occursin("^{[",tex(grouped))
    @test String(latex(same;labels=Dict(same.physical=>LaTeXStrings.L"Q"))) == "\$Q\$"
    @test String(latex(same;labels=Dict(same=>LaTeXStrings.L"Z"))) == "\$Z\$"
    @test sprint(show,same) == "q1.operators.q1.charge"
    exact=String(latex(a;labels=Dict(a=>LaTeXStrings.L"Z")))
    @test exact == "\$Z\$"
    i=Interaction(:drive,(p)*x)
    @test occursin("H_{",tex(i)) && !occursin("parameters",tex(i))
    @test occursin("e",tex(val(exp(p))))
end

@testset "read-only summaries and recipe graphs" begin
    calls=Ref(0)
    d=QuantumDevice(:inspection)
    generator=(dim->(calls[]+=1;error("display invoked generator")))
    q=add_component!(d,Component(:q,(EC=Symbolics.variable(:q_EC),),Dict(Symbolics.variable(:q_EC)=>.2),
        Dict(OperatorRef(:q,:charge)=>generator),op(:q,:charge),"custom transmon","alternate label",(;);dimension=9))
    r=Recipe(d,[q];initial_dims=Dict(q=>31),states=Dict(q=>[3,0,2]),max_dimension=0)
    g=Symbolics.variable(:g)
    r.overrides[g] = .1
    add_interaction!(r,Interaction(:local,(g)*r.inputs.q.operators.charge))
    add_recipe!(d,:r,r)
    plain(x)=repr(MIME"text/plain"(),x)
    @test occursin("none",plain(QuantumDevice(:empty)))
    @test occursin("alternate label",plain(d))
    @test occursin("registered physical interactions: none",plain(d))
    @test occursin("recipe-local",plain(d))
    @test occursin("idle parameters",plain(q))
    @test occursin("9",plain(q))
    @test occursin("Initial dimension: 31",plain(r))
    @test occursin("[3, 0, 2]",plain(r))
    @test occursin("unlimited",plain(r))
    @test occursin("local",plain(r))
    @test occursin("inputs",plain(only(r.interactions)))
    @test !occursin("\n",sprint(show,r))
    @test !occursin("\n",repr(MIME"text/plain"(),r;context=:compact=>true))
    @test occursin("Projected dimension: 3",plain(graph(d,r)))
    @test occursin("Initial dimension: 31",plain(graph(r)))
    @test occursin("Initial dimension: 9",plain(graph(d,Recipe(d,[q]))))
    @test occursin("Initial dimension: 9",plain(graph(Recipe(d,[q]))))
    @test occursin("Leaf: q",plain(graph(Leaf(component=:q))))
    @test occursin("unresolved",plain(graph(Combine(inputs=[Input(:saved,:r,[0])]))))
    @test occursin("local",plain(graph(d,Combine(inputs=[Input(:saved,:r,[0])]))))
    @test occursin("missing registered",plain(graph(d,:missing)))
    oversized=Recipe(d,[q];initial_dims=Dict(q=>10001),max_dimension=1)
    @test occursin("10001",plain(graph(d,oversized)))
    # Two named occurrences sharing one source must each expand; only the path is active.
    shared=Combine(inputs=[Input(:a,:r,[0]),Input(:b,:r,[0])])
    sharedtext=plain(graph(d,shared))
    @test length(findall("Leaf: q",sharedtext))==2
    @test !occursin("cycle",sharedtext)
    cycle=Combine(inputs=[Input(:self,:cycle,[0])]);d.recipes[:cycle]=cycle
    @test occursin("cycle detected",plain(graph(d,:cycle)))
    @test_throws MethodError (d.recipes[:unsupported] = 42)
    @test !haskey(d.recipes, :unsupported)
    resolved=ResolvedRecipe(r,Dict(g=>.3),[:q=>ResolvedRecipe(r.inputs.q.recipe,Dict{Symbolics.Num,Number}(),Pair{Symbol,ResolvedRecipe}[])])
    @test occursin("resolved build values",plain(resolved))
    @test occursin("resolved build values: g = 0.3",plain(graph(resolved)))
    @test occursin("[3, 0, 2]",plain(graph(resolved)))
    @test occursin("none",QuantumDevices.list_summary(IOBuffer(),Symbol[]))
    limited=IOContext(IOBuffer(),:limit=>true,:displaysize=>(9,40))
    @test occursin("20 total",QuantumDevices.list_summary(limited,1:20))
    @test calls[]==0
    @test r.overrides[g]==.1 && !hasproperty(only(r.interactions),:parameters)
    @test r.states[:q]==[3,0,2]
    @test occursin("upstream inputs",plain(graph(d,r)))
    @test !occursin("\n",sprint(show,graph(d,r)))
end

@testset "captured dimensions and declared override names" begin
    calls = Ref(0)
    generator = dim -> (calls[] += 1; error("inspection invoked generator"))
    d = QuantumDevice(:captured_dimensions)
    variable = Symbolics.variable(:q_frequency)
    component(dimension) = Component(:q, (frequency=variable,), Dict(variable=>5.),
        Dict(OperatorRef(:q,:x)=>generator), op(:q,:x), "custom", "q", (;); dimension)
    q = add_component!(d, component(9))
    automatic = Recipe(d, [q])
    explicit = Recipe(d, [q]; initial_dims=Dict(q=>13))
    raw = Leaf(component=:q)
    bound = Recipe(d, raw)
    add_recipe!(d, :saved, automatic)
    captured = d.recipes[:saved]
    nested = Recipe(automatic; states=[0,1])
    d.components[:q] = component(17)
    plain(x; width=80) = repr(MIME"text/plain"(), x; context=:displaysize=>(100,width))
    for recipe in (automatic, captured, draft(captured), nested, bound)
        @test occursin("Initial dimension: 9", plain(recipe))
        @test occursin("Initial dimension: 9", plain(graph(d,recipe)))
        @test QuantumDevices.resolve_node(d,recipe).dimension == (recipe === nested ? 2 : 9)
    end
    @test occursin("Initial dimension: 13", plain(explicit))
    @test occursin("default/unknown", plain(graph(raw)))
    @test occursin("Initial dimension: 17", plain(graph(d,raw)))
    @test occursin("Initial dimension: 17", plain(Recipe(d,raw)))
    @test raw.dimension === nothing
    @test occursin("initial dimension: 9", plain(bound.inputs.upstream.recipe))

    alpha, zeta = Symbolics.variable(:alpha), Symbolics.variable(:zeta)
    automatic.overrides[zeta] = 9876.54321
    automatic.overrides[alpha] = 1234.56789
    leaf = Leaf(component=:q, dimension=9, parameters=Dict(zeta=>9876.54321, alpha=>1234.56789))
    for recipe in (automatic, leaf)
        for shown in (recipe, graph(recipe))
            output = plain(shown)
            @test occursin("• alpha\n", output)
            @test occursin("• zeta", output)
            @test first(findfirst("alpha", output)) < first(findfirst("zeta", output))
            @test !occursin("1234.56789", output)
            @test !occursin("9876.54321", output)
            narrow = plain(shown; width=38)
            @test all(textwidth(line)<=38 for line in split(narrow,'\n'))
            @test occursin("• alpha", narrow)
        end
        @test !occursin("9876.54321", sprint(show,recipe))
        @test recipe.overrides[zeta] == 9876.54321
    end
    long_name = "q_frequency_with_a_long_captured_component_name"
    long_leaf = Leaf(component=:q, parameters=Dict(Symbolics.variable(Symbol(long_name))=>1234.56789))
    wrapped = plain(graph(long_leaf); width=38)
    @test all(textwidth(line)<=38 for line in split(wrapped,'\n'))
    @test occursin("  • " * first(long_name,34) * "\n    " * last(long_name,length(long_name)-34), wrapped)
    @test calls[] == 0
end

@testset "spacious graph layout" begin
    d=QuantumDevice(:spacious)
    q1=add_component!(d,make_transmon(:q1,.25,18.))
    c=add_component!(d,make_transmon(:coupler,.3,30.))
    q2=add_component!(d,make_transmon(:q2,.26,19.))
    r=Recipe(d,[q1,c,q2];initial_dims=Dict(q1=>31,c=>31,q2=>31),states=Dict(q1=>0:3,c=>0:4,q2=>0:3))
    output=repr(MIME"text/plain"(),graph(d,r))
    @test occursin("target [combine]\nProjected dimension: 80",output)
    @test occursin("├── q1\n│   Retained states: 0:3\n│   Leaf: q1\n│   Initial dimension: 31",output)
    @test occursin("│\n├── coupler",output)
    @test occursin("└── q2\n    Retained states: 0:3\n    Leaf: q2",output)
    @test !occursin(" → ",output)
    pair=Recipe(d,[q1,c];states=Dict(q1=>0:3,c=>0:4))
    nested=Recipe(d,[q1,c,q2];inputs=(pair=pair,),states=Dict(:pair=>0:5,q2=>0:3))
    nestedtext=repr(MIME"text/plain"(),graph(d,nested))
    @test occursin("├── pair\n│   Retained states: 0:5\n│   [combine]\n│   Projected dimension: 20",nestedtext)
    @test occursin("│   ├── q1",nestedtext)
    narrow=repr(MIME"text/plain"(),graph(d,r);context=:displaysize=>(40,38))
    @test all(textwidth(line)<=38 for line in split(narrow,'\n'))
    @test !occursin('\n',repr(MIME"text/plain"(),graph(d,r);context=:compact=>true))
end

@testset "TrackedData key-range summaries" begin
    function display_fixture(keys;steps=(20,),tracked=true,rows=length(keys))
        shape=length(steps)==1 ? (rows,) : (rows,length(steps))
        raw=fill(9876.54321,shape)
        quality=tracked ? (overlaps=ones(shape),) : nothing
        diagnostics=tracked ? [LabelDiagnostic(1.,0.,false,false) for _ in 1:rows] : nothing
        TrackingResult(keys,steps,20,raw,(energies=copy(raw),),zeros(Int,shape),quality,diagnostics;tracked)
    end
    keys=Tuple((i,j,k) for i in 0:3 for j in 0:4 for k in 0:3)
    result=display_fixture(keys)
    expected="TrackedData\n  Number of Tracked Objects: 80\n  Number of Saved Steps:     1\n\n  Key ranges:\n    1: 0:3\n    2: 0:4\n    3: 0:3"
    output=repr(MIME"text/plain"(),result.states)
    @test output==expected
    matrix=display_fixture(keys;steps=(1,2,3))
    matrixtext=repr(MIME"text/plain"(),matrix.states)
    @test occursin("Tracked Objects: 80",matrixtext)
    @test occursin("Saved Steps:     3",matrixtext)
    @test !occursin("240",matrixtext)
    @test occursin("Saved Steps:     3",repr(MIME"text/plain"(),matrix.diagnostics))
    sparsekeys=display_fixture(((4,0),(0,0),(2,0)))
    sparsetext=repr(MIME"text/plain"(),sparsekeys.states)
    @test occursin("1: [0, 2, 4]",sparsetext)
    @test occursin("2: 0",sparsetext)
    @test !occursin("0:4",sparsetext)
    generic=display_fixture((:alpha,"line\nbreak"))
    generictext=repr(MIME"text/plain"(),generic.states)
    @test occursin("[:alpha, \"line\\nbreak\"]",generictext)
    @test !occursin("    1:",generictext)
    mixed=display_fixture(((0,),(1,2)))
    @test occursin("[(0,), (1, 2)]",repr(MIME"text/plain"(),mixed.states))
    untracked=display_fixture(();tracked=false,rows=7)
    @test occursin("Tracked Objects: 7",repr(MIME"text/plain"(),untracked.states))
    @test occursin("Key ranges:\n    unavailable",repr(MIME"text/plain"(),untracked.states))
    limited=display_fixture(Tuple(Symbol("key",i) for i in 1:40))
    context=IOContext(IOBuffer(),:limit=>true,:displaysize=>(12,40))
    limitedtext=repr(MIME"text/plain"(),limited.states;context)
    @test occursin("… (40 keys)",limitedtext)
    @test !occursin(":key40",limitedtext)
    @test limitedtext==repr(MIME"text/plain"(),limited.states;context)
    longvalues=display_fixture(Tuple((2i,) for i in 0:39))
    @test occursin("… (40 values)",repr(MIME"text/plain"(),longvalues.states;context))
    compact=repr(MIME"text/plain"(),result.states;context=IOContext(IOBuffer(),:compact=>true,:limit=>true))
    @test compact=="TrackedData(objects=80, saved steps=1)"
    @test result.states[1]==9876.54321
    @test result.states[1:2] isa Vector{Float64}
    @test occursin("9876",repr(MIME"text/plain"(),result.states[1:2]))
end

@testset "planned recipe execution across tracking stages" begin
    d = QuantumDevice(:planned_display)
    q1 = add_component!(d, make_qubit(:q1))
    q2 = add_component!(d, make_qubit(:q2))
    q3 = add_component!(d, make_qubit(:q3))
    # Inspection deliberately uses a larger leaf basis than qubit generators support.
    # Any attempt to numerically build these declarations would fail.
    intermediate = Recipe(d, [q1,q2,q3]; initial_dims=Dict(q1=>121,q2=>121,q3=>121),
        states=Dict(q1=>0:9,q2=>0:9,q3=>0:9),
        interactions=[Interaction(:coupling, .01*q1.operators["x"]*q2.operators["x"])])
    labels = [(i,j,k) for i in 0:4 for j in 0:4 for k in 0:4]
    final = Recipe(intermediate; states=labels,max_dimension=125)
    outer = Recipe(final; states=[(0,0,0),(1,1,1)])
    plain(x) = repr(MIME"text/plain"(),x;context=:displaysize=>(100,120))
    output = plain(outer)
    @test occursin("Planned build",output)
    @test count("pure reduction of upstream dressed states",output) == 2
    @test count("no new state tracking",output) == 2
    @test count("perform dressed-state tracking",output) == 1
    @test occursin("20 samples, :quick",output)
    @test occursin("Projected dimension: 1000",output)
    @test occursin("Projected dimension: 125",output)
    @test count("Initial dimension: 121",output) == 3
    @test count("initialize occupation labels (no state tracking)",output) == 3
    @test occursin("125 occupation labels · Cartesian product · axes 1=0:4; 2=0:4; 3=0:4",output)
    @test occursin("2 occupation labels · sparse selection; axis coverage only",output)
    @test !occursin("(4, 4, 4)",output)
    @test !occursin("initial dimension upstream",output)
    @test !occursin("dressing: enabled",output)
    @test !occursin("(4, 4, 4)",sprint(show, final))
    gapped = Recipe(intermediate; states=[(i,0,0) for i in 0:2:100])
    @test occursin("51 selected levels; gaps",plain(gapped))
    @test !occursin("98, 100",plain(gapped))
    @test occursin("inherit upstream labels and diagnostics",plain(graph(final)))
    disabled = Recipe(final;states=[0],dressing=false)
    @test occursin("Tracking: disabled; discard upstream labels and diagnostics",plain(disabled))
    @test count("perform dressed-state tracking",plain(disabled)) == 1
    untracked = Recipe(d,[q1,q2];dressing=false)
    @test occursin("Tracking: disabled; no occupation labels",plain(untracked))
    @test !occursin("perform dressed-state tracking",plain(untracked))
    initialized = Recipe(d,[q1])
    @test occursin("perform dressed-state tracking (2 samples",plain(initialized))
    left = Recipe(d,[q1,q2];interactions=[Interaction(:left,.01*q1.operators["x"]*q2.operators["x"])])
    right = Recipe(d,[q3])
    combined = Recipe((left=Recipe(left;states=[0,1]),right=right);
        interactions=[Interaction(:right,.01*q2.operators["x"]*q3.operators["x"])])
    @test count("perform dressed-state tracking",plain(combined)) == 3
    @test count("no new state tracking",plain(combined)) == 1
    add_recipe!(d,:intermediate,intermediate)
    named = Recipe(d,:intermediate;states=[0,1])
    @test occursin("pure reduction of upstream dressed states",plain(named))
    @test occursin("no new state tracking",plain(graph(d,named)))
    @test occursin("Projected dimension: 1000",plain(graph(d,named)))
    @test !occursin('\n',repr(MIME"text/plain"(),final;context=:compact=>true))
end
