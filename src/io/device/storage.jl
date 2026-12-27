# Registry paths and gate names are independent; explicit aliases share one saved gate ID.
function _repository_record(repository, w, gates, identities, path = "gates")
    _validate_gate_repository(repository)
    entries = Dict{String, Any}()
    for name in sort!(collect(keys(repository));by=string)
        value = repository[name]
        segment = _save_folder_name(name)
        gate_path = "$path/$segment"
        if value isa Dict
            entries[String(name)] = Dict(
                "kind" => "group",
                "entries" => _repository_record(value, w, gates, identities, gate_path),
            )
        else
            id = get!(identities, value) do
                next = "g$(length(gates)+1)"
                gates[next] = isnothing(w.context) ? _encode_record(value, w, gate_path) :
                    save(value, w.context; path = gate_path)
                next
            end
            entries[String(name)] = Dict("kind" => "gate", "id" => id)
        end
    end
    return entries
end
function _restore_repository!(repository, record, gates, path = "gates", active = Base.IdSet())
    record in active && _ioerror(path, "cyclic repository manifest")
    push!(active, record)
    try
        for (name, node) in record
            if node["kind"] == "group"
                child = Dict{Symbol, Union{Dict, QuantumGate}}()
                _restore_repository!(child, node["entries"], gates, "$path/$name", active)
                repository[Symbol(name)] = child
            elseif node["kind"] == "gate"
                haskey(gates, node["id"]) || _ioerror(path, "unknown gate ID")
                repository[Symbol(name)] = gates[node["id"]]
            else
                _ioerror(path, "unknown repository node")
            end
        end
    finally
        delete!(active, record)
    end
end
function save(device::QuantumDevice, context::BundleWriter; path)
    _validate_device_definitions(device)
    w = context.writer
    physical = (;
        name = device.name, components = device.components, interactions = device.interactions,
        recipes = device.recipes, metadata = device.metadata, control_maps = device.control_maps,
    )
    definition = _encode_record(physical, w, path)
    gates = Dict{String,Any}()
    repository = _repository_record(device.gates, w, gates, IdDict())
    return (; definition, gates, repository)
end

# Prepare every record and source before creating a filesystem staging area.
function _prepare_device_bundle(device; code_sources)
    context = BundleWriter(; code_sources)
    saved = save(device, context; path = "device")
    sources = _capture_sources(context.writer, code_sources)
    return (; w = context.writer, context = saved.definition, saved.gates, saved.repository,
        sources, nodes = context.nodes, root_kind = "device", root = nothing)
end

function _prepare_object_bundle(object; code_sources)
    context = BundleWriter(; code_sources)
    root = save(object, context; path = ".")
    sources = _capture_sources(context.writer, code_sources)
    return (; w = context.writer, context = nothing, gates = Dict{String,Any}(), repository = Dict(),
        sources, nodes = context.nodes, root_kind = _saved_kind(object), root)
end

function _write_bundle!(stage, bundle; native_checkpoint)
    (; w, context, gates, repository, sources, nodes, root_kind, root) = bundle
    root_kind == "device" && _write_yaml(joinpath(stage, "definitions/device.yaml"), context)
    for (id, record) in w.recipes
        _write_yaml(joinpath(stage, "recipes/$id.yaml"), record)
    end
    for (_, node) in nodes
        _write_yaml(_bundle_path(stage, node.file),
            Dict("version" => 1, "kind" => node.kind, "value" => node.record))
    end
    mkpath(joinpath(stage, "payloads"))
    JLD2.jldopen(joinpath(stage, "payloads/arrays.jld2"), "w") do file
        for (id, array) in w.arrays
            file[id] = array
        end
    end
    source_records = Any[]
    for (id, source) in sources
        for (relative, bytes) in source.bytes
            file = _bundle_path(stage, "code/$id/$relative")
            mkpath(dirname(file))
            write(file, bytes)
        end
        codecs = [Dict("id" => key, "version" => codec.version)
                  for (key, codec) in _IO_CODECS if codec.source_id == id]
        push!(source_records, Dict(
            "id" => id,
            "entrypoint" => source.entrypoint,
            "module_name" => source.module_name,
            "dependencies" => source.dependencies,
            "files" => sort!(collect(keys(source.bytes))),
            "codecs" => codecs,
        ))
    end
    if native_checkpoint
        mkpath(joinpath(stage, "checkpoints"))
        JLD2.jldsave(joinpath(stage, "checkpoints/native.jld2"); solutions = w.native)
    end
    files = Dict{String, String}()
    for (root, dirs, names) in walkdir(stage), name in names
        file = joinpath(root, name)
        files[relpath(file, stage)] = _file_digest(file)
    end
    manifest = Dict(
        "format" => "quantumdevices.bundle",
        "schema" => 7,
        "root_kind" => root_kind,
        "root" => root,
        "object_nodes" => Dict(id => node.file for (id, node) in nodes),
        "producer" => _environment_fingerprint(),
        "definition" => root_kind == "device" ? "definitions/device.yaml" : nothing,
        "recipe_nodes" => Dict(id => "recipes/$id.yaml" for id in keys(w.recipes)),
        "gate_nodes" => Dict(id => nodes[ref["id"]].file for (id, ref) in gates),
        "gates" => repository,
        "payload" => "payloads/arrays.jld2",
        "code" => source_records,
        "native_checkpoint" => native_checkpoint,
        "files" => files,
    )
    _write_yaml(joinpath(stage, "device.yaml"), manifest)
    return stage
end

# Read verified data only. No user source, custom decoder or native object runs here.
function _read_bundle(root; include_native = false)
    manifest = _read_manifest(root; include_native)
    arrays = Dict{String, Any}()
    JLD2.jldopen(_declared_file(root, manifest, manifest["payload"]), "r") do file
        for id in keys(file)
            dataset = JLD2.get_dataset(file, id)
            dataset.datatype == JLD2.h5fieldtype(file, UInt8, UInt8, Val{false}) && isempty(dataset.attributes) ||
                _ioerror("payload/$id", "only raw UInt8 datasets are accepted")
            array = JLD2.read_dataset(dataset)
            array isa Vector{UInt8} || _ioerror("payload/$id", "nonprimitive numerical payload")
            arrays[id] = array
        end
    end
    recipes = Dict(id => YAML.load_file(_declared_file(root, manifest, file)) for (id, file) in manifest["recipe_nodes"])
    all(recipe_fingerprint(record) == id for (id, record) in recipes) || _ioerror(root, "recipe content ID mismatch")
    current = manifest["schema"] in (6, 7)
    kind = current ? manifest["root_kind"] : "device"
    kind in ("device", "gate", "gate_recipe", "recipe", "pulse", "pulse_recipe", "envelope", "control_map") ||
        _ioerror(root, "unknown root kind")
    nodes = current ? Dict(id => YAML.load_file(_declared_file(root, manifest, file))
                          for (id, file) in manifest["object_nodes"]) : Dict{String,Any}()
    for (id, node) in nodes
        Set(keys(node)) == Set(("version", "kind", "value")) && node["version"] == 1 &&
            node["kind"] in ("gate", "gate_recipe", "recipe", "control", "pulse", "pulse_recipe", "envelope", "control_map") ||
            _ioerror("objects/$id", "unsupported saved object schema")
    end
    definition = kind == "device" ? YAML.load_file(_declared_file(root, manifest, manifest["definition"])) : nothing
    gate_records = if current
        paths = Dict(file => id for (id, file) in manifest["object_nodes"])
        Dict(id => Dict("tag" => "node_ref", "id" => get(paths, file) do
            _ioerror(file, "gate file is not a declared object node")
        end) for (id, file) in manifest["gate_nodes"])
    else
        Dict(id => YAML.load_file(_declared_file(root, manifest, file)) for (id, file) in manifest["gate_nodes"])
    end
    records = Any[definition, values(recipes)..., values(gate_records)..., values(nodes)...]
    current && push!(records, manifest["root"])
    _validate_saved_references(records, nodes, recipes; allow_nodes = current)
    return (; manifest, arrays, recipes, definition, gate_records, nodes, kind)
end

function _validate_native_checkpoint(root, manifest; load_native, trusted_native)
    load_native || return nothing
    trusted_native || _ioerror(root, "native checkpoint requires trusted_native=true")
    manifest["native_checkpoint"] || _ioerror(root, "bundle has no native checkpoint")
    manifest["producer"] == _environment_fingerprint() ||
        _ioerror(root, "native checkpoint environment is incompatible")
    _declared_file(root, manifest, "checkpoints/native.jld2")
    return nothing
end

function _restore_bundle(root, bundle; allow_code, load_native)
    (; manifest, arrays, recipes, definition, gate_records, nodes, kind) = bundle
    _load_bundle_code!(root, manifest; allow_code)
    native = Dict{String, Any}()
    if load_native
        native = JLD2.load(_declared_file(root, manifest, "checkpoints/native.jld2"), "solutions")
    end
    report = NamedTuple[]
    _migrate_legacy_physical_values!(Any[definition, values(recipes)..., values(gate_records)..., values(nodes)...];
        schema = manifest["schema"], report)
    if manifest["schema"] < 6
        if manifest["schema"] == 1
            foreach(_migrate_control_map_records!, values(recipes))
            _migrate_control_map_records!(definition)
            foreach(_migrate_control_map_records!, values(gate_records))
        end
        _migrate_operator_records!(definition, recipes, gate_records; schema = manifest["schema"])
        _migrate_parameter_records!(definition, recipes, gate_records; schema = manifest["schema"], report)
        _migrate_recipe_input_records!(definition, recipes, gate_records; schema = manifest["schema"])
    end
    r = RecordReader(recipes, arrays, Dict(), Set(), Dict(), native)
    merge!(r.nodes, nodes)
    if kind != "device"
        object = Base.invokelatest(_decode_record, manifest["root"], r, "root")
        _saved_kind(object) == kind || _ioerror(root, "root object kind mismatch")
        return object, report
    end
    context = Base.invokelatest(_decode_record, definition, r, "device")
    manifest["schema"] in (2, 3, 4, 5, 6, 7) && !hasproperty(context, :control_maps) &&
        _ioerror("device", "schema 2/3/4 requires the control_maps registry field")
    device = Base.invokelatest(QuantumDevice, context)
    gates = Dict(id => Base.invokelatest(_decode_record, record, r, "gates/$id") for (id, record) in gate_records)
    for (id, gate) in gates
        Base.invokelatest(_validate_stored_gate, gate, "gates/$id")
    end
    _restore_repository!(device.gates, manifest["gates"], gates)
    _validate_device_definitions(device)
    return device, report
end
