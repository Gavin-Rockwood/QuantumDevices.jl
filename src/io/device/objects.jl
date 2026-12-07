_saved_kind(object) = _ioerror("saved object", "unsupported object kind $(typeof(object))")
_validate_restored_object(object, path) = object
_validate_restored_object(gate::QuantumGate, path) = _validate_stored_gate(gate, path)

_saved_kind(::QuantumGate) = "gate"
_saved_kind(::GateRecipe) = "gate_recipe"
_saved_kind(::Recipe) = "recipe"
_saved_kind(::Control) = "control"
_saved_kind(::AbstractPulse) = "pulse"
_saved_kind(::AbstractPulseRecipe) = "pulse_recipe"
_saved_kind(::AbstractEnvelope) = "envelope"

# Typed hooks preserve the existing inline codec for plain RecordWriter callers.
function _encode_save_family(object::QuantumGate, writer, path)
    isnothing(writer.context) && return nothing
    return save(object, writer.context; path = _node_path(writer.context, path, object.name))
end
function _encode_save_family(object::Control, writer, path)
    isnothing(writer.context) && return nothing
    return save(object, writer.context; path = _node_path(writer.context, path, object.name))
end
function _encode_save_family(object::Union{GateRecipe,AbstractPulse,AbstractPulseRecipe,AbstractEnvelope}, writer, path)
    isnothing(writer.context) && return nothing
    return save(object, writer.context; path = _node_path(writer.context, path))
end

# Each method saves its owned fields through the same writer. Typed child hooks
# call save again, so a gate owns its recipe/controls, and pulses own their recipes,
# envelopes and sequence members. Runtime closures are still reconstructed, not saved.
function save(gate::QuantumGate, context::BundleWriter; path)
    return _save_node(gate, context, path, "gate") do
        _validate_stored_gate(gate, path)
        _domain_record(gate, context.writer, path)
    end
end
function save(recipe::GateRecipe, context::BundleWriter; path)
    return _save_node(recipe, context, path, "gate_recipe") do
        _domain_record(recipe, context.writer, path)
    end
end
function save(recipe::Recipe, context::BundleWriter; path)
    return _save_node(recipe,context,path,"recipe") do
        intern_recipe!(context.writer,recipe,path)
    end
end
function save(control::Control, context::BundleWriter; path)
    return _save_node(control, context, path, "control") do
        _domain_record(control, context.writer, path)
    end
end
function save(pulse::AbstractPulse, context::BundleWriter; path)
    return _save_node(pulse, context, path, "pulse") do
        _domain_record(pulse, context.writer, path)
    end
end
function save(recipe::AbstractPulseRecipe, context::BundleWriter; path)
    return _save_node(recipe, context, path, "pulse_recipe") do
        _domain_record(recipe, context.writer, path)
    end
end
function save(envelope::AbstractEnvelope, context::BundleWriter; path)
    return _save_node(envelope, context, path, "envelope") do
        _domain_record(envelope, context.writer, path)
    end
end

"""
    save(gate::QuantumGate; path=pwd(), overwrite=false, code_sources=Dict(), native_checkpoint=false)
    save(object::Union{GateRecipe,AbstractPulse,AbstractPulseRecipe,AbstractEnvelope}; name, path=pwd(), kwargs...)

Save an independent object bundle in `path/gate_name/`, or `path/name/` for an
unnamed object. Return its absolute normalized directory. `name` must be one folder
component. [`load`](@ref) returns the saved object type. Gate calibration provenance
is retained; an external working model/device reference remains external. Saving
does not infer device ownership or build a model. Child fragments inside a bundle
share root recipe/array pools; use a separate save to make a standalone bundle.
"""
function save(gate::QuantumGate; path::AbstractString = pwd(), overwrite = false,
    code_sources = Dict(), native_checkpoint = false)
    destination = joinpath(_device_directory(path), _save_folder_name(gate.name))
    return _save_object_bundle(destination, gate; overwrite, code_sources, native_checkpoint)
end
function save(object::Union{GateRecipe,AbstractPulse,AbstractPulseRecipe,AbstractEnvelope}; name,
    path::AbstractString = pwd(), overwrite = false, code_sources = Dict(), native_checkpoint = false)
    destination = joinpath(_device_directory(path), _save_folder_name(name))
    return _save_object_bundle(destination, object; overwrite, code_sources, native_checkpoint)
end

"""Save a model recipe in `path/name/`, defaulting to its own `recipe.name`."""
function save(recipe::Recipe; name=recipe.name,path::AbstractString=pwd(),overwrite=false,
    code_sources=Dict(),native_checkpoint=false)
    destination = joinpath(_device_directory(path),_save_folder_name(name))
    return _save_object_bundle(destination,recipe;overwrite,code_sources,native_checkpoint)
end

_saved_kind(::AbstractControlMap) = "control_map"
function _encode_save_family(map::AbstractControlMap, writer, path)
    (isnothing(writer.context) || writer.inline_control_maps) && return nothing
    return save(map, writer.context; path=_node_path(writer.context, path, map.name))
end
function save(map::AbstractControlMap, context::BundleWriter; path)
    return _save_node(map, context, path, "control_map") do
        _control_map_record(map, context.writer, path)
    end
end
"""
    save(map::AbstractControlMap; name=map.name, path=pwd(), overwrite=false,
         code_sources=Dict(), native_checkpoint=false)

Save a standalone control-map bundle in `path/name/` and return its absolute
normalized directory. Custom responses require an explicit registered IO codec;
source-dependent codecs also require declared `code_sources` and trusted loading.
Preparation completes before the destination transaction commits.
"""
function save(map::AbstractControlMap; name=map.name, path::AbstractString=pwd(), overwrite=false,
    code_sources=Dict(), native_checkpoint=false)
    destination = joinpath(_device_directory(path), _save_folder_name(name))
    return _save_object_bundle(destination, map; overwrite, code_sources, native_checkpoint)
end
