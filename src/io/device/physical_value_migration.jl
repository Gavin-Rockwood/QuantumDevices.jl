# Only historical physical-value slots change. Complex expression literals,
# matrices, pulse payloads and optimizer records keep their original values.
function _legacy_physical_slot!(record, path, identity, report)
    get(record, "tag", nothing) == "complex" || return nothing
    function primitive(value)
        tag = get(value, "tag", nothing)
        tag in ("number", "bigfloat") && return true
        return tag == "rational" && primitive(value["n"]) && primitive(value["d"])
    end
    primitive(record["real"]) && primitive(record["imag"]) ||
        _ioerror(path, "legacy physical input $identity must be a finite real number; use two real inputs for a complex coefficient")
    reader = RecordReader(Dict(), Dict(), Dict(), Set(), Dict(), Dict())
    value = _decode_record(record, reader, path)
    isfinite(value) && iszero(imag(value)) && physical_value(real(value)) ||
        _ioerror(path, "legacy physical input $identity has value $value; rewrite its complex coefficient with two real inputs before migration")
    replacement = _encode_record(real(value), RecordWriter(), path)
    empty!(record)
    merge!(record, replacement)
    push!(report, (; path, variable = identity, value, action = :normalized_real))
    return nothing
end

function _migrate_legacy_physical_values!(records; schema, report)
    schema <= 6 || return nothing
    function migrate_map(record, path)
        get(record, "tag", nothing) in ("dict", "recipe_map") || return nothing
        for (i, entry) in enumerate(record["entries"])
            key, value = entry
            identity = get(key, "name", get(key, "value", "input[$i]"))
            _legacy_physical_slot!(value, "$path/$identity", identity, report)
        end
        return nothing
    end
    function visit(record, path)
        if record isa AbstractDict
            kind = get(record, "kind", nothing)
            fields = get(record, "fields", nothing)
            if fields isa AbstractDict
                if kind in ("Leaf", "Combine", "CompositeRecipe", "Component", "ResolvedRecipe", "PreparedGate")
                    haskey(fields, "parameters") && migrate_map(fields["parameters"], "$path/parameters")
                    haskey(fields, "input_defaults") && migrate_map(fields["input_defaults"], "$path/input_defaults")
                elseif kind == "Interaction"
                    haskey(fields, "defaults") && migrate_map(fields["defaults"], "$path/defaults")
                elseif kind == "Control" && haskey(fields, "relative")
                    _legacy_physical_slot!(fields["relative"], "$path/relative", "relative baseline", report)
                end
            end
            for (key, value) in record
                visit(value, "$path/$key")
            end
        elseif record isa AbstractVector
            for (i, value) in enumerate(record)
                visit(value, "$path/$i")
            end
        end
        return nothing
    end
    for (i, record) in enumerate(records)
        visit(record, "records/$i")
    end
    return nothing
end
