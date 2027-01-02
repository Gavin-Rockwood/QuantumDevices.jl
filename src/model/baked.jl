# A branch occurs once per alias path, even when definitions share a source.
struct BakedBranch
    node::BuildNode
    children::Vector{BakedBranch}
    frame::NamedTuple
    model::NumericalModel
    evaluator::Union{Nothing,SQT.NumericalEvaluator}
end

"""Reusable captured recipe and reference projection frames, created by [`bake`](@ref).

Only identities declared `free` on a retained stage may vary in `build(baked)`.
Reference data is read-only during evaluation; returned models own their arrays.
"""
struct BakedRecipe
    branch::BakedBranch
    parameters::ParameterValues
    free::Set{Num}
    display_aliases::Dict{Tuple,Symbol}
end
BakedRecipe(branch,parameters,free) = BakedRecipe(branch,parameters,free,Dict{Tuple,Symbol}())

projection_free(definition) = definition isa CompositeRecipe ? Set{Num}(definition.free) : Set{Num}()
projection_at(definition) = definition isa CompositeRecipe ? Dict{Num,Number}(definition.at) : Dict{Num,Number}()

function baked_frame(node, models; projectors=nothing, indices=nothing)
    node.definition isa Leaf && return construction_frame(node)
    if symbolic_continuation(node.definition)
        child = only(models)
        identity = model_identity(child)
        return (;kind=:continuation, identity, products=child.operator_products,
            operators=child.operators, initial=child.H, models, indices=Vector{Int}[],
            projectors=QuantumObject[], tree=[only(node.aliases)=>child.recipe])
    end
    if isnothing(projectors)
        indices, projectors = selected_inputs(node, models)
    end
    identities = qeye.(size.(projectors, 2))
    identity = ktensor(identities)
    products = projected_products(models, projectors, node.required_products)
    initial = 0*identity
    for j in eachindex(models)
        local_hamiltonian = projectors[j]'*models[j].H*projectors[j]
        initial += ktensor([k == j ? local_hamiltonian : identities[k] for k in eachindex(models)])
    end
    operators = Dict{OperatorRef,QuantumObject}(ref=>products[((ref,false),)] for ref in node.public_operators)
    tree = [alias=>model.recipe for (alias,model) in zip(node.aliases,models)]
    return (;kind=:composite, identity, products, operators, initial, models, indices, projectors, tree)
end

function fixed_eigensystem(reference, H; options=normalize_dressing_options((;)), tracking_threads=1, split_diagnostics=false)
    energies, rotation = diagonalize(H)
    reference.tracking.tracked || return untracked_eigensystem(energies, rotation, reference.components)
    target = eigensystem_kets(rotation, length(energies))
    tracking = track_states([collect(reference.states), target];
        keys=reference.tracking.keys, other=(energies=[collect(reference.energies), energies],),
        save_steps=:end, method=options.method, tracking_threads,
        degeneracy_atol=options.degeneracy_atol, degeneracy_rtol=options.degeneracy_rtol,
        overlap_threshold=options.overlap_threshold)
    cumulative = inherit_reference_diagnostics(tracking, reference.tracking)
    if split_diagnostics
        rows = [(; baking=phase.baking, evaluation=merge_phase(phase.evaluation, diagnostic))
            for (phase, diagnostic) in zip(diagnostic_phases(reference.tracking), getfield(tracking, :_diagnostics))]
        cumulative = with_phases(cumulative, rows)
    end
    return DressedStates(energy_ordered_tracking(cumulative), reference.components)
end

function cached_phases(model::NumericalModel)
    tracking = model.eigensystem.tracking
    tracking.tracked || return model
    annotated = with_phases(tracking, diagnostic_phases(tracking))
    return NumericalModel(model.recipe, model.H, DressedStates(annotated, model.eigensystem.components), model.owners)
end

function assemble_baked_frame(node, frame; reference=nothing, evaluator=nothing, solve=true, dressed_threads=nothing, tracking_threads=missing, split_diagnostics=false)
    if !isnothing(evaluator)
        H = hermiticity_cleanup(evaluator(node.parameters), DEFAULT_HERM_CHECK)
    elseif !isnothing(reference) || node.definition isa Leaf || frame.kind === :continuation || !isnothing(node.derivation)
        H = compile_hamiltonian(node.hamiltonian_terms, frame.products, node.parameters, Set{Num}(), frame.identity)
    else
        interaction = compile_hamiltonian(node.interaction_terms, frame.products, node.parameters,
            Set{Num}(), frame.identity; herm_check=0)
        H = hermiticity_cleanup(frame.initial+interaction, DEFAULT_HERM_CHECK)
    end
    eigensystem = if !solve && !isnothing(reference)
        reference.eigensystem
    elseif !isnothing(reference)
        options = node.definition isa Leaf ? normalize_dressing_options((;)) : node.definition.dressing_options
        workers = tracking_sample_workers(options, dressed_threads, tracking_threads)
        fixed_eigensystem(reference.eigensystem, H; options, tracking_threads=workers, split_diagnostics)
    elseif node.definition isa Leaf
        energies, rotation = diagonalize(H)
        leaf = leaf_eigensystem(only(node.owners), energies, rotation)
        split_diagnostics ? DressedStates(evaluation_phases(leaf.tracking), leaf.components) : leaf
    elseif frame.kind === :continuation
        fixed_eigensystem(only(frame.models).eigensystem, H;
            options=node.definition.dressing_options, split_diagnostics,
            tracking_threads=tracking_sample_workers(node.definition.dressing_options, dressed_threads, tracking_threads))
    else
        composite_eigensystem(node.definition, frame.models, frame.indices,
            frame.initial, H-frame.initial, H; dressed_threads, tracking_threads, split_diagnostics)
    end
    resolved = resolved_stage(node, frame.tree, frame)
    return NumericalModel(resolved, H, eigensystem, Set(node.owners))
end

# Reduced operators are independent atoms: SQT never multiplies separately
# projected factors. A single numerical space preserves the captured QT dims.
function prepare_branch_evaluator(node, frame)
    isempty(node.hamiltonian_terms) && return nothing
    owner = gensym(:baked_words)
    atoms = Dict{Tuple,DeviceExpr}()
    assignments = Dict{DeviceExpr,QuantumObject}()
    expression = nothing
    for (word,coefficient) in node.hamiltonian_terms
        atom = get!(atoms, word) do
            op(owner, Symbol(:word_, length(atoms)+1))
        end
        assignments[atom] = frame.products[word]
        term = coefficient*atom
        expression = isnothing(expression) ? term : expression+term
    end
    evaluator = try
        SQT.prepare_numeric(expression, assignments, node.parameters;
            herm_check=0, max_dims=max(1000, node.dimension))
    catch error
        # A valid complete-word build may use scalar operations outside SQT's
        # reusable compiler. Keep the established numerical compiler available.
        error isa ArgumentError || rethrow()
        return nothing
    end
    reference = evaluator()
    reference isa QuantumObject && reference.dimensions == frame.identity.dimensions ||
        throw(DimensionMismatch("baked evaluator must preserve captured operator dimensions"))
    return evaluator
end

# Explicit anchors change projector references, never the effective parameter tree.
function bake_stage(node; dressed_threads=nothing, tracking_threads=missing)
    symbolic_continuation(node.definition) && return bake_symbolic_chain(node; dressed_threads, tracking_threads)
    anchors = projection_at(node.definition)
    anchored = isempty(anchors) ? node : deepcopy(node)
    if !isempty(anchors)
        set_branch_values!(anchored, anchors)
    end
    children = [bake_stage(child; dressed_threads, tracking_threads) for child in anchored.children]
    models = [child.model for child in children]
    frame = baked_frame(anchored, models)
    model = assemble_baked_frame(anchored, frame; dressed_threads, tracking_threads)
    evaluator = prepare_branch_evaluator(anchored, frame)
    branch = BakedBranch(anchored, children, frame, model, evaluator)
    isempty(anchors) && return branch
    evaluated, _ = evaluate_branch(branch, node; dressed_threads, tracking_threads)
    return BakedBranch(node, children, frame, evaluated, evaluator)
end

function symbolic_chain_nodes(node)
    chain = BuildNode[]
    anchor = node
    while symbolic_continuation(anchor.definition)
        push!(chain, anchor)
        anchor = only(anchor.children)
    end
    return chain, anchor
end

function symbolic_chain_records(chain, anchor, children, frame;
    prepare_evaluators=true, dressed_threads=nothing, tracking_threads=missing, split_diagnostics=false)
    final = first(chain)
    H = compile_hamiltonian(final.hamiltonian_terms, frame.products, final.parameters, Set{Num}(), frame.identity)
    eigensystem = if frame.kind === :leaf
        energies, rotation = diagonalize(H)
        leaf = final.definition.dressing ? leaf_eigensystem(only(final.owners), energies, rotation) :
            untracked_eigensystem(energies, rotation, Tuple(final.owners))
        split_diagnostics ? DressedStates(evaluation_phases(leaf.tracking), leaf.components) : leaf
    else
        composite_eigensystem(final.definition, frame.models, frame.indices,
            frame.initial, H-frame.initial, H; dressed_threads, tracking_threads, split_diagnostics)
    end
    # Intermediate symbolic records carry the terminal eigensystem only as
    # unused execution data; their actual formulas and matrices stay captured.
    # They never supply eigenstates to a selection or trigger an extra solve.
    anchor_H = compile_hamiltonian(anchor.hamiltonian_terms, frame.products, anchor.parameters, Set{Num}(), frame.identity)
    model = NumericalModel(resolved_stage(anchor, frame.tree, frame), anchor_H, eigensystem, Set(anchor.owners))
    evaluator = prepare_evaluators ? prepare_branch_evaluator(anchor, frame) : nothing
    branch = BakedBranch(anchor, children, frame, model, evaluator)
    for stage in reverse(chain)
        stage_frame = merge(frame, (;kind=:continuation, models=[branch.model],
            tree=[only(stage.aliases)=>branch.model.recipe]))
        stage_H = compile_hamiltonian(stage.hamiltonian_terms, frame.products, stage.parameters, Set{Num}(), frame.identity)
        model = NumericalModel(resolved_stage(stage, stage_frame.tree, stage_frame), stage_H, eigensystem, Set(stage.owners))
        evaluator = prepare_evaluators ? prepare_branch_evaluator(stage, stage_frame) : nothing
        branch = BakedBranch(stage, [branch], stage_frame, model, evaluator)
    end
    return branch
end

function bake_symbolic_chain(node; dressed_threads=nothing, tracking_threads=missing)
    chain, anchor = symbolic_chain_nodes(node)
    children = [bake_stage(child; dressed_threads, tracking_threads) for child in anchor.children]
    frame = baked_frame(anchor, [child.model for child in children])
    return symbolic_chain_records(chain, anchor, children, frame; dressed_threads, tracking_threads)
end

function set_branch_values!(node, values)
    for variable in keys(node.parameters)
        haskey(values, variable) && (node.parameters[variable] = values[variable])
    end
    foreach(child -> set_branch_values!(child, values), node.children)
    return node
end

function branch_frame_changes(branch, node)
    changed = Set{Num}(v for (v,value) in node.parameters if !isequal(value, branch.model.parameters[v]))
    isempty(changed) && return false
    node.definition isa Leaf && return false
    any(branch_frame_changes(child,target) for (child,target) in zip(branch.children,node.children)) && return true
    # An unselected join retains complete child spaces. Its captured rotations
    # are a coordinate choice, not an adaptive truncation boundary.
    return !symbolic_continuation(node.definition) && !all(isnothing, node.selections) &&
        !issubset(changed, projection_free(node.definition))
end

function evaluate_branch(branch, node; solve=true, dressed_threads=nothing, tracking_threads=missing, split_diagnostics=false)
    changed = Set{Num}(v for (v,value) in node.parameters if !isequal(value, branch.model.parameters[v]))
    isempty(changed) && return (split_diagnostics ? cached_phases(branch.model) : branch.model), false
    same_frame = !branch_frame_changes(branch, node)
    if symbolic_continuation(node.definition) && !same_frame
        chain, anchor = symbolic_chain_nodes(node)
        reference = branch
        while symbolic_continuation(reference.node.definition)
            reference = only(reference.children)
        end
        models = [first(evaluate_branch(child, target; dressed_threads, tracking_threads, split_diagnostics))
            for (child,target) in zip(reference.children,anchor.children)]
        frame = baked_frame(anchor, models)
        rebuilt = symbolic_chain_records(chain, anchor, reference.children, frame;
            prepare_evaluators=false, dressed_threads, tracking_threads, split_diagnostics)
        return rebuilt.model, true
    end
    results = [evaluate_branch(child, target; solve=!same_frame, dressed_threads, tracking_threads,
        split_diagnostics=split_diagnostics && !same_frame)
        for (child,target) in zip(branch.children,node.children)]
    models = NumericalModel[first(result) for result in results]
    frame = if node.definition isa Leaf
        branch.frame
    elseif same_frame
        # Reevaluate complete words in captured coordinates without regenerating
        # products or solving upstream states used only by a fixed projector.
        tree = [alias=>model.recipe for (alias,model) in zip(node.aliases,models)]
        merge(branch.frame, (;models, tree))
    else
        baked_frame(node, models)
    end
    model = assemble_baked_frame(node, frame; reference=same_frame ? branch.model : nothing, solve,
        evaluator=same_frame ? branch.evaluator : nothing, dressed_threads, tracking_threads, split_diagnostics)
    return model, !same_frame
end

"""
    bake(device, recipe; parameters=Dict(), dressed_threads=nothing, tracking_threads=missing)

Capture a recipe and construct its reference frames once. Subsequent
`build(baked; parameters=...)` calls vary declared free identities independently.
Local retained projections keep their reference columns; downstream selections
remain adaptive unless they also declare those identities free. Hamiltonians
retain frequency units and complete ordered products are evaluated before projection.
The same keywords apply when `recipe` is a `PreparedRecipe`.

- `dressed_threads=nothing`: use each recipe's `dressing_options.thread_count`;
  a positive `Int` overrides the number of dressing sample workers.
- `tracking_threads=missing`: inherit that worker count; a positive `Int` sets
  tracking workers independently. Set both counts to `1` for serial execution.

Workers are capped by available Julia default-pool threads and the work available.
These execution settings leave captured recipe options unchanged.
"""
function bake(device::QuantumDevice, recipe::Union{Recipe,Symbol}; parameters=Dict(),
    dressed_threads=nothing, tracking_threads=missing)
    validate_dressed_threads(dressed_threads)
    validate_tracking_threads(tracking_threads; inherit=true)
    node, values = prepare_node(device, recipe, parameters)
    branch = bake_stage(node; dressed_threads, tracking_threads)
    free = Set{Num}()
    function collect_free(stage)
        union!(free, projection_free(stage.node.definition))
        foreach(collect_free, stage.children)
    end
    collect_free(branch)
    return BakedRecipe(branch, ParameterValues(values), free)
end

"""
    build(baked::BakedRecipe; parameters=Dict(), dressed_threads=nothing, tracking_threads=missing)

Evaluate one operating point using captured reference frames. Overrides must
name finite real values for declared free inputs. Each call starts from the
baked values and returns independent numerical storage.

- `dressed_threads=nothing`: use captured recipe sample worker counts when a
  changed operating point requires downstream dressing; a positive `Int` overrides them.
- `tracking_threads=missing`: inherit the effective sample worker count; a positive
  `Int` controls tracking workers independently. Set both to `1` for serial work.

Workers are capped by available Julia default-pool threads and the work available.
Captured reference frames remain reusable regardless of these execution settings.

Tracked results retain cumulative label diagnostics. For each occupation `key`,
`model.labeling.accuracy.phases(key)` separates `baking` and `evaluation`
diagnostics. A phase is `nothing` when it contributed no diagnostic. Unchanged
builds report baking history only. Fixed-frame matches preserve reference
warnings, and adaptive stages combine selected child histories with their new
tracking ramp. Each call evaluates independently from the captured defaults.
"""
function build(baked::BakedRecipe; parameters=Dict(), dressed_threads=nothing, tracking_threads=missing)
    validate_dressed_threads(dressed_threads)
    validate_tracking_threads(tracking_threads; inherit=true)
    normalized = Dict{Num,Number}()
    for (key,value) in pairs(parameters)
        variable = try
            parameter_identity(baked.parameters, key)
        catch error
            error isa KeyError || rethrow()
            throw(ArgumentError("unknown baked input $(repr(key))"))
        end
        variable in baked.free || throw(ArgumentError("baked input $variable is not declared free"))
        physical_value(value) || throw(ArgumentError("parameter values must be finite concrete real numbers"))
        haskey(normalized,variable) && throw(ArgumentError("duplicate baked input $variable"))
        normalized[variable] = value
    end
    node = deepcopy(baked.branch.node)
    set_branch_values!(node, merge(Dict(baked.parameters), normalized))
    model, _ = evaluate_branch(baked.branch, node; dressed_threads, tracking_threads, split_diagnostics=true)
    return deepcopy(model)
end
