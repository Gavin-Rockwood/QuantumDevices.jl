# One context per save: only registered gate aliases share object IDs. Every
# other occurrence is encoded in its current recipe scope and decoded independently.
struct BundleWriter
    writer::RecordWriter
    nodes::Dict{String,Any}
    active::Base.IdSet{Any}
    folders::Vector{String}
end
function BundleWriter(; code_sources)
    writer = RecordWriter(; code_sources)
    context = BundleWriter(writer, Dict{String,Any}(), Base.IdSet(), String[])
    writer.context = context
    return context
end

function _save_node(f, object, context, path, kind)
    object in context.active && _ioerror(path, "cyclic saved object")
    id = "n$(length(context.nodes)+1)"
    file = path == "." ? "$kind.yaml" : "$path/$kind.yaml"
    context.nodes[id] = (; file, kind, record = nothing)
    push!(context.active, object)
    push!(context.folders, path)
    try
        record = f()
        context.nodes[id] = (; file, kind, record)
    finally
        pop!(context.folders)
        delete!(context.active, object)
    end
    return Dict("tag" => "node_ref", "id" => id)
end

# Diagnostic paths may contain arbitrary dictionary keys. They never determine
# storage locations: children are placed under the currently saved node instead.
function _node_path(context, diagnostic_path)
    parent = isempty(context.folders) ? "objects" : last(context.folders)
    return replace(normpath("$parent/objects/n$(length(context.nodes)+1)"), '\\' => '/')
end
_node_path(context, diagnostic_path, name) = _node_path(context, diagnostic_path) * "/" * _save_folder_name(name)

function _restore_saved_node(reference, reader, path)
    id = reference["id"]
    haskey(reader.nodes, id) || _ioerror(path, "unknown saved object $id")
    id in reader.active_nodes && _ioerror(path, "cyclic saved object references")
    push!(reader.active_nodes, id)
    try
        node = reader.nodes[id]
        value = _decode_record(node["value"], reader, path)
        _saved_kind(value) == node["kind"] || _ioerror(path, "saved object kind mismatch")
        return _validate_restored_object(value, path)
    finally
        delete!(reader.active_nodes, id)
    end
end

# Validate reference graphs without executing a codec, included source or native
# decoder. Old schema records must never acquire the new reference protocol.
function _validate_saved_references(records, nodes, recipes; allow_nodes)
    active = Set{Tuple{Symbol,String}}()
    checked = Set{Tuple{Symbol,String}}()
    containers = Base.IdSet()
    function visit(record)
        record isa Union{AbstractDict,AbstractVector} || return nothing
        record in containers && _ioerror("records", "cyclic logical record")
        push!(containers, record)
        try
            if record isa AbstractDict
                tag = get(record, "tag", nothing)
                if tag in ("node_ref", "recipe_ref")
                    tag == "node_ref" && !allow_nodes && _ioerror("records", "node_ref requires schema 6 or later")
                    id = record["id"]
                    id isa String || _ioerror("records", "reference ID must be a string")
                    key = (tag == "node_ref" ? :node : :recipe, id)
                    table = tag == "node_ref" ? nodes : recipes
                    haskey(table, id) || _ioerror("records", "unknown reference $id")
                    key in active && _ioerror("records", "cyclic object/recipe references")
                    if !(key in checked)
                        push!(active, key)
                        visit(table[id])
                        delete!(active, key)
                        push!(checked, key)
                    end
                end
                foreach(visit, values(record))
            else
                foreach(visit, record)
            end
        finally
            delete!(containers, record)
        end
        return nothing
    end
    foreach(visit, records)
    return nothing
end
