using YAML, SHA
include("codecs.jl")
include("records.jl")
include("control_maps.jl")
include("symbolics.jl")
include("expressions.jl")
include("procedures.jl")
include("physical_value_migration.jl")
include("recipes.jl")
include("generator_migration.jl")
include("parameter_migration.jl")
include("recipe_input_migration.jl")
include("quantum.jl")
include("recipe_assignments.jl")
include("domain.jl")
include("analysis.jl")
include("manifest.jl")
include("validation.jl")
include("paths.jl")
include("transaction.jl")
include("tree.jl")
include("objects.jl")
include("storage.jl")

"""
    save(device::QuantumDevice; path=pwd(), overwrite=false, code_sources=Dict(), native_checkpoint=false)

Save the complete device in `path/device_name/` and return its absolute normalized
folder path. `path` names the parent directory; the device name must be a single
folder component. Replace only that device folder with `overwrite=true`.
Custom values require explicit codecs; bundled source and native checkpoint
options have the same contracts as [`save_device`](@ref). Never builds or evolves.
"""
function save(
    device::QuantumDevice;
    path::AbstractString = pwd(), overwrite = false, code_sources = Dict(), native_checkpoint = false,
)
    destination = _device_save_destination(device, path)
    return save_device(destination, device; overwrite, code_sources, native_checkpoint)
end

"""
    save_device(folder, device; overwrite=false, code_sources=Dict(), native_checkpoint=false)

Legacy exact-destination interface: write the complete device directly in `folder`
(no device-name subfolder). Return its absolute normalized path, without trailing
separators. New code can use [`save`](@ref) with a parent `path` instead.
Recipes are content-interned; custom values need registered codecs and explicit
source files. Only registered gates and attached artifacts are saved. Never builds
or evolves. A verified sibling stage is published with ordinary-exception rollback
on replacement; this is not a concurrent-writer lock or crash-durability guarantee.
"""
function save_device(
    folder::AbstractString, device::QuantumDevice;
    overwrite = false, code_sources = Dict(), native_checkpoint = false,
)
    destination = _device_directory(folder)
    _validate_save_destination(destination; overwrite)
    bundle = _prepare_device_bundle(device; code_sources)
    return _with_bundle_stage(destination) do stage
        _write_bundle!(stage, bundle; native_checkpoint)
        _read_bundle(stage; include_native = native_checkpoint)
        _commit_bundle!(stage, destination; overwrite)
    end
end

"""
    load_device(folder; allow_code=false, load_native=false, trusted_native=false, migration_report=nothing)

Eagerly restore a complete device without building or simulating. Validate files,
record IDs and primitive payloads before executing bundled code or decoding native
objects. Bundled Julia source executes in Main only with opt-in; its global side
effects cannot be rolled back. Native checkpoints require independent trust and
exact environment compatibility; portable summaries are the default.
Supply a vector as `migration_report` to collect dropped/unavailable legacy input
notices after successful reconstruction; otherwise a nonempty report gets one
informational summary. Loading never rewrites the saved folder.
"""
function load_device(
    folder::AbstractString;
    allow_code = false, load_native = false, trusted_native = false, migration_report = nothing,
)
    return _load_saved_bundle(folder; allow_code, load_native, trusted_native, migration_report, expected_kind = "device")
end

"""
    load(folder; allow_code=false, load_native=false, trusted_native=false, migration_report=nothing)

Restore the root object of a complete saved device, gate, pulse, recipe or envelope
bundle. Nested fragments depend on their root's shared files and cannot be loaded
alone. Historical schemas 1–6 remain readable; schemas 6 and 7 support object roots. Code/native trust and migration
report options have the same meaning as [`load_device`](@ref).
"""
function load(folder::AbstractString; allow_code = false, load_native = false,
    trusted_native = false, migration_report = nothing)
    return _load_saved_bundle(folder; allow_code, load_native, trusted_native, migration_report)
end

function _load_saved_bundle(folder; allow_code, load_native, trusted_native, migration_report, expected_kind = nothing)
    migration_report isa Union{Nothing,AbstractVector} ||
        throw(ArgumentError("migration_report must be a vector or nothing"))
    root = _device_directory(folder)
    load_native && !trusted_native && _ioerror(root, "native checkpoint requires trusted_native=true")
    bundle = _read_bundle(root; include_native = load_native)
    isnothing(expected_kind) || bundle.kind == expected_kind || _ioerror(root, "bundle root is not a $expected_kind")
    _validate_native_checkpoint(root, bundle.manifest; load_native, trusted_native)
    object, report = _restore_bundle(root, bundle; allow_code, load_native)
    isnothing(migration_report) || append!(migration_report, report)
    isnothing(migration_report) && !isempty(report) && @info "Device parameter migration" notices=length(report)
    return object
end

function _save_object_bundle(destination, object; overwrite, code_sources, native_checkpoint)
    _validate_save_destination(destination; overwrite)
    bundle = _prepare_object_bundle(object; code_sources)
    return _with_bundle_stage(destination) do stage
        _write_bundle!(stage, bundle; native_checkpoint)
        _read_bundle(stage; include_native = native_checkpoint)
        _commit_bundle!(stage, destination; overwrite)
    end
end
