# Keep the caller's lexical path (for example /tmp), but remove trailing separators.
_device_directory(folder::AbstractString) = joinpath(splitpath(normpath(abspath(folder)))...)

function _device_save_destination(device::QuantumDevice, path::AbstractString)
    return joinpath(_device_directory(path), _save_folder_name(device.name))
end

function _save_folder_name(input)
    input isa Union{Symbol,AbstractString} || throw(ArgumentError("save name must be a Symbol or string"))
    name = String(input)
    !isempty(name) && name ∉ (".", "..") && !isabspath(name) &&
        !occursin('/', name) && !occursin('\\', name) && !occursin('\0', name) &&
        !occursin(r"^[A-Za-z]:", name) ||
        throw(ArgumentError("save name must be a single folder name"))
    return name
end

function _directory_contains(parent, child)
    relative = relpath(child, parent)
    return relative == "." || (!isabspath(relative) && first(splitpath(relative)) != "..")
end

# Resolve existing ancestors without requiring the destination to exist yet.
function _physical_directory(path)
    ancestor = path
    missing_parts = String[]
    while !ispath(ancestor) && !islink(ancestor)
        push!(missing_parts, basename(ancestor))
        ancestor = dirname(ancestor)
    end
    isdir(ancestor) || _ioerror(path, "existing path ancestor is not a directory")
    return joinpath(realpath(ancestor), reverse(missing_parts)...)
end

function _validate_save_destination(destination; overwrite)
    dirname(destination) == destination && _ioerror(destination, "filesystem root is not a save destination")
    islink(destination) && _ioerror(destination, "destination symlinks are forbidden")
    ispath(destination) && !isdir(destination) && _ioerror(destination, "destination is not a directory")
    current = _device_directory(pwd())
    (_directory_contains(destination, current) ||
     _directory_contains(_physical_directory(destination), realpath(current))) &&
        _ioerror(destination, "destination contains the working directory")
    ispath(destination) && !overwrite && _ioerror(destination, "destination exists; use overwrite=true")
    return destination
end

function _validate_bundle_stage(stage, destination)
    islink(stage) && _ioerror(stage, "staging directory may not be a symlink")
    isdir(stage) || _ioerror(stage, "staging directory is missing")
    physical_stage = _physical_directory(stage)
    physical_destination = _physical_directory(destination)
    (_directory_contains(stage, destination) || _directory_contains(destination, stage) ||
     _directory_contains(physical_stage, physical_destination) ||
     _directory_contains(physical_destination, physical_stage)) &&
        _ioerror(stage, "staging directory and destination must not overlap")
    realpath(dirname(stage)) == realpath(dirname(destination)) ||
        _ioerror(stage, "staging directory must be a sibling of the destination")
    _directory_contains(physical_stage, realpath(pwd())) &&
        _ioerror(stage, "staging directory contains the working directory")
    return nothing
end
