# Builtins save immutable definitions only, never compiled closures or preparation callables.
_control_map_record(map::AbstractControlMap,w,path) = _custom_record(map,w,path)
function _restore_control_map(d,r,path)
    get(d,"version",nothing) in (1,2) || _ioerror(path,"unsupported control map version")
    d["kind"] != "general" && d["version"] != 1 && _ioerror(path,"unsupported legacy control map version")
    f = _decode_record(d["fields"],r,path)
    f isa NamedTuple || _ioerror(path,"invalid control map fields")
    if d["kind"]=="general"
        return _restore_general_control_map(f,r,path; version=d["version"])
    elseif d["kind"]=="affine"
        Set(keys(f))==Set((:name,:inputs,:outputs,:response,:offset,:input_bounds,:output_bounds,:metadata)) || _ioerror(path,"affine map field schema mismatch")
        size(f.response) == (length(f.outputs),length(f.inputs)) || _ioerror(path,"affine response dimensions differ")
        scalar = length(f.inputs) == length(f.outputs) == 1
        callable = scalar ? PolynomialResponse([only(f.offset),only(f.response)]) : _MatrixResponse(f.response,f.offset)
        return _general_control_map(f.name,_FunctionResponse(callable,nothing;scalar),f.inputs,f.outputs,
            f.input_bounds,f.output_bounds,f.metadata)
    elseif d["kind"]=="tabulated"
        Set(keys(f))==Set((:name,:input,:output,:voltage_knots,:flux_knots,:derivation,:metadata,:extrapolation)) || _ioerror(path,"tabulated map field schema mismatch")
        return ControlMap(f.name;input=f.input,output=f.output,points=collect(f.voltage_knots),
            values=collect(f.flux_knots),derivation=f.derivation,metadata=f.metadata,extrapolation=f.extrapolation)
    end
    _ioerror(path,"unknown control map kind")
end
# Schema 1 had direct controls only. Add empty fields without consulting registries.
function _migrate_control_map_records!(record)
    if record isa AbstractDict
        if get(record,"kind",nothing) in ("Leaf","Combine","CompositeRecipe") && haskey(record,"fields") && !haskey(record["fields"],"control_maps")
            record["fields"]["control_maps"] = Dict("tag"=>"dict","entries"=>Any[])
        end
        foreach(_migrate_control_map_records!,values(record))
    elseif record isa AbstractVector
        foreach(_migrate_control_map_records!,record)
    end
    return record
end

function _control_map_record(map::ControlMap, w, path)
    response = map.response
    payload = if response isa _SampledResponse
        (;kind=:sampled, version=1, points=collect(response.points), values=collect(response.values))
    elseif response.callable isa PolynomialResponse
        (;kind=:polynomial, version=1, coefficients=collect(response.callable.coefficients), scalar=response.scalar)
    elseif response.callable isa _MatrixResponse
        matrix = response.callable
        (;kind=:matrix, version=1, coefficients=reshape(collect(matrix.coefficients),matrix.rows,matrix.columns), offset=collect(matrix.offset), scalar=false)
    else
        # An explicit custom codec, never automatic function/closure serialization.
        (;kind=:function, version=1, callable=response.callable,
            parameters=isnothing(response.parameters) ? nothing : collect(response.parameters), scalar=response.scalar)
    end
    fields = (;name=map.name, inputs=collect(map.inputs), outputs=collect(map.outputs),
        input_bounds=isnothing(map.input_bounds) ? nothing : collect(map.input_bounds),
        output_bounds=isnothing(map.output_bounds) ? nothing : collect(map.output_bounds), metadata=map.metadata,
        derivation=map.derivation, response=payload)
    return Dict("tag"=>"control_map", "kind"=>"general", "version"=>2, "fields"=>_encode_record(fields,w,path))
end
function _restore_general_control_map(f, r, path; version)
    expected = (:name,:inputs,:outputs,:input_bounds,:output_bounds,:metadata,:response)
    version == 2 && (expected = (expected...,:derivation))
    Set(keys(f)) == Set(expected) || _ioerror(path,"general map field schema mismatch")
    derivation = version == 1 ? nothing : f.derivation
    response = f.response
    response isa NamedTuple && get(response,:version,nothing) == 1 || _ioerror(path,"unsupported response version")
    kind = get(response,:kind,nothing)
    if kind === :sampled
        Set(keys(response)) == Set((:kind,:version,:points,:values)) || _ioerror(path,"sampled response field schema mismatch")
        length(f.inputs) == length(f.outputs) == 1 || _ioerror(path,"sampled response requires scalar axes")
        return _general_control_map(f.name,_SampledResponse(response.points,response.values),f.inputs,f.outputs,f.input_bounds,f.output_bounds,f.metadata,derivation)
    elseif kind === :polynomial
        Set(keys(response)) == Set((:kind,:version,:coefficients,:scalar)) || _ioerror(path,"polynomial response field schema mismatch")
        callable, parameters = PolynomialResponse(response.coefficients), nothing
    elseif kind === :matrix
        Set(keys(response)) == Set((:kind,:version,:coefficients,:offset,:scalar)) || _ioerror(path,"matrix response field schema mismatch")
        response.scalar === false || _ioerror(path,"matrix response requires plural axes")
        size(response.coefficients) == (length(f.outputs),length(f.inputs)) || _ioerror(path,"matrix response dimensions differ")
        callable, parameters = _MatrixResponse(response.coefficients,response.offset), nothing
    elseif kind === :function
        Set(keys(response)) == Set((:kind,:version,:callable,:parameters,:scalar)) || _ioerror(path,"function response field schema mismatch")
        callable, parameters = response.callable, response.parameters
    else
        _ioerror(path,"unknown response kind")
    end
    response.scalar isa Bool || _ioerror(path,"invalid scalar response declaration")
    if response.scalar
        length(f.inputs) == length(f.outputs) == 1 || _ioerror(path,"scalar response requires scalar axes")
    end
    return _general_control_map(f.name,_FunctionResponse(callable,parameters;scalar=response.scalar),f.inputs,f.outputs,f.input_bounds,f.output_bounds,f.metadata,derivation)
end
