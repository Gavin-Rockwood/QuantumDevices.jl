# Cleanup is best effort: it must not turn a successful publication into a failed
# save, or hide the original write/publication error. The path supports recovery.
function _cleanup_bundle_path(path; cleanup = rm)
    try
        cleanup(path; recursive = true)
        return true
    catch error
        @warn "Bundle cleanup failed; remove the retained path manually" path exception=(error, catch_backtrace())
        return false
    end
end

function _with_bundle_stage(f, destination; cleanup = rm)
    mkpath(dirname(destination))
    stage = _device_directory(mktempdir(dirname(destination); prefix = ".quantumdevices-stage-"))
    try
        return f(stage)
    finally
        ispath(stage) && _cleanup_bundle_path(stage; cleanup)
    end
end

function _restore_bundle_backup!(backup, destination, original; rename, cleanup)
    try
        (ispath(destination) || islink(destination)) &&
            _ioerror(destination, "rollback destination is occupied")
        rename(backup, destination)
    catch rollback
        throw(CompositeException(Any[
            ErrorException("rollback failed; original directory retained at $backup"),
            original,
            rollback,
        ]))
    end
    _cleanup_bundle_path(dirname(backup); cleanup)
    return nothing
end

# Sibling renames support rollback for ordinary exceptions, not crash durability
# or synchronization with concurrent filesystem writers.
function _commit_bundle!(stage, destination; overwrite = false, rename = mv, cleanup = rm)
    stage = _device_directory(stage)
    destination = _device_directory(destination)
    _validate_save_destination(destination; overwrite)
    _validate_bundle_stage(stage, destination)
    backup = nothing
    if isdir(destination)
        holder = _device_directory(mktempdir(dirname(destination); prefix = ".quantumdevices-backup-"))
        backup = joinpath(holder, "original")
        try
            rename(destination, backup)
        catch original
            # A custom mover may throw after moving. Never remove a holder that
            # contains the original directory, even on this first transition.
            if ispath(backup) || islink(backup)
                _restore_bundle_backup!(backup, destination, original; rename, cleanup)
            else
                _cleanup_bundle_path(holder; cleanup)
            end
            rethrow()
        end
    end
    try
        (ispath(destination) || islink(destination)) &&
            _ioerror(destination, "destination appeared before publication")
        rename(stage, destination)
    catch original
        isnothing(backup) || _restore_bundle_backup!(backup, destination, original; rename, cleanup)
        rethrow()
    end
    isnothing(backup) || _cleanup_bundle_path(dirname(backup); cleanup)
    return destination
end
