# An authentic pre-node-reference writer for small legacy migration fixtures.
# Keep this independent of the current writer's schema and child layout.
function write_legacy_device_bundle(folder, device)
    QD = QuantumDevices
    writer = QD.RecordWriter()
    physical = (; name = device.name, components = device.components, interactions = device.interactions,
        recipes = device.recipes, metadata = device.metadata, control_maps = device.control_maps)
    definition = QD._encode_record(physical, writer, "device")
    gates = Dict{String,Any}()
    repository = QD._repository_record(device.gates, writer, gates, IdDict())
    QD._write_yaml(joinpath(folder, "definitions/device.yaml"), definition)
    for (id, record) in writer.recipes
        QD._write_yaml(joinpath(folder, "recipes/$id.yaml"), record)
    end
    for (id, record) in gates
        QD._write_yaml(joinpath(folder, "gates/$id.yaml"), record)
    end
    mkpath(joinpath(folder, "payloads"))
    QD.JLD2.jldopen(joinpath(folder, "payloads/arrays.jld2"), "w") do file
        for (id, bytes) in writer.arrays
            file[id] = bytes
        end
    end
    files = Dict(relpath(joinpath(root, name), folder) => QD._file_digest(joinpath(root, name))
        for (root, _, names) in walkdir(folder) for name in names)
    manifest = Dict("format" => "quantumdevices.device", "schema" => 5,
        "producer" => QD._environment_fingerprint(), "definition" => "definitions/device.yaml",
        "recipe_nodes" => Dict(id => "recipes/$id.yaml" for id in keys(writer.recipes)),
        "gate_nodes" => Dict(id => "gates/$id.yaml" for id in keys(gates)), "gates" => repository,
        "payload" => "payloads/arrays.jld2", "code" => [], "native_checkpoint" => false, "files" => files)
    QD._write_yaml(joinpath(folder, "device.yaml"), manifest)
    return folder
end
