# Saving and loading objects

See the [workflow diagrams](../getting_started/workflow.md) for how this fits into
the complete device-to-result workflow.

`save` writes a shareable directory with a manifest, a
content-deduplicated recipe DAG, gate records, and primitive numerical payloads.
`load` eagerly restores the saved root object; `load_device` requires a device.
Loading does not build models,
calibrating gates, or evolving states. Captured calibration models are saved for
replay; an ordinary model or evolution is included only when explicitly attached.

```julia
add_gate!(device, (:CZ, :small_model), gate)
attach_artifact!(gate, :population_trace, evolution)
folder = save(device; path="devices") # writes devices/<device.name>/
restored = load_device(folder)
gate = get_gate(restored, (:CZ, :small_model))
# Explicit work after loading:
# evolve(gate.calibration)
# problem = CalibrationProblem(gate.calibration)
```

`add_gate!` and `replace_gate!` capture concrete model recipes in `device.recipes`
and change the working gate's `model_recipe` to the registered name. Equivalent
definitions reuse an existing name; otherwise the embedded recipe's name is used,
unless that name already holds an incompatible definition. Gate-only coefficient overrides become
defaults on the corresponding added terms, keeping the shared model reusable.
Calibration snapshots remain independent. Recipe comparison uses the derived,
read-only `recipe.hash` as a candidate filter followed by complete comparison.
The fingerprint is process-local because callables compare by binding identity;
the lookup cache is derived and is not saved.

`detach(device, gate)` returns an independent gate with a concrete model recipe,
resolving the current registered definition without changing the device. Its
controls, metadata, calibration and artifacts are independent copies. Use it for
standalone saving or cached-model compilation without a recipe registry:
`save(detach(device, gate); path="gates")`. `detach` also accepts a `GateRecipe`,
a model `Recipe`, or a registered recipe name. A cached model must still match
the detached definition; replacing a registry definition does not make an older
cached model compatible.

The repository path is independent of `gate.name`. Duplicate insertion errors;
use `replace_gate!` explicitly. `move_gate!(device, :CZ, (:CZ, :small_model))`
changes the repository location without renaming the gate or changing its saved
calibration. Moves do no filesystem IO. Working recipes and historical snapshots
remain independent after loading even when their definitions share a saved recipe
node. Definition reuse does not cache numerical builds or merge tensor inputs.

`save(device; path=pwd())` writes to `path/device.name/`, and `save(gate;
path=pwd())` writes to `path/gate.name/`. Pulses, envelopes, pulse recipes and
gate recipes require a name, for example `save(pulse; name="drive",
path="exports")`. Every supported public object type has a `save` method;
recursive records share the root bundle's pools and one transaction. A model
recipe can be saved directly with `save(recipe; path="recipes")`; its name is
the default folder name, and `load` restores the recipe. Recipe names survive
copies, drafts, detachment and loading; older nameless records receive a generated
name. Load any
saved root object with `load(folder)`, or use `load_device(folder)` when a
device is required. For an exact destination, the legacy
`save_device(folder, device; ...)` uses the same writer. The file-oriented
`save_pulse` and `load_pulse` APIs remain unchanged.

Use `overwrite=true` to replace the destination object folder. Trailing slashes
in paths are normalized safely. Saving stages and verifies a sibling directory
before committing, retaining the old destination for rollback on ordinary
exceptions. It does not guarantee crash durability or coordinate concurrent
writers; synchronize concurrent edits yourself.

### Custom source and codecs

Unknown callables and metadata fail with their logical object path. Register a
stable codec ID/configuration rather than relying on anonymous closure capture:

```julia
module LabControls
using QuantumDevices
struct Width
    value::Float64
end
register_io_codec!("lab.width", Width; version=1,
    encode=x -> (; value=x.value), decode=c -> Width(c.value),
    source_id="lab_controls")
end
```

Supply its explicitly authored source with
`code_sources=Dict("lab_controls" => "LabControls.jl")`. For relative helper
includes use a descriptor with `root`, `entrypoint`, `module_name`, `files`, and
`dependencies`; dependencies are package names, optionally `Name=exact.version`. Missing packages or mismatched explicit versions fail without installation. Only declared contained files are bundled. Load with
`load(folder; allow_code=true)` to include the named module entrypoint in
`Main` and register its codecs automatically. This executes arbitrary Julia code
in your process; it is not a sandbox. No packages are installed automatically.
Identical registered module/source content is reused; conflicting content or an
unknown existing `Main` module requires a fresh session or another module name.
All source descriptors and native checkpoint prerequisites are validated before
source execution. Effects of user code on global or external state cannot be
rolled back. Loaded source bytes are retained so another save can re-bundle them
after the original folder moves.

### Portable results and optional native checkpoints

The default result stores an ordinary summary (`u`, native `retcode`, and objective
when available), while preserving owned `fitted_values`, all calibration settings,
parameterization, target/state order, validation and physical provenance. Replay
and continuation use those records and do not require the original optimizer.
The summary is not an `OptimizationSolution`; unsupported backend-specific data
is not silently converted into an objective or iteration count.

`save(...; native_checkpoint=true)` also saves original native optimizer
objects. Loading these requires both `load_native=true` and `trusted_native=true`
and matching Julia/package environment. Native deserialization is an independent
trust decision from bundled source execution. Portable loading never opens that
checkpoint. Legacy `save_pulse`/`load_pulse` remains available and retains its
previous native callable-serialization limitations; it is not the strict folder
format.

## Files and compatibility

The root `device.yaml` declares format/schema, registered gate paths and all
internal files with digests. `definitions/device.yaml` holds physical context;
`recipes/<content-id>.yaml` holds each distinct recipe node once;
`gates/<registry-key>/gate.yaml` holds a gate record, with pulse fragments
under the gate folder. Nested registry paths keep their structure, for example
`gates/CZ/small_model/gate.yaml`. Gate IDs remain internal manifest references;
the gate's own name adds no directory level. Aliases share one record at the first
registry path visited in sorted order;
`payloads/arrays.jld2` contains raw primitive numerical bytes in little-endian order. Custom source trees
and optional native checkpoints occupy separate directories. IDs are local to a
save and distinguish gates even when their names match. Gate aliases remain
shared, and registered names may reference one recipe node; embedded nodes in
saved captures remain embedded when loaded. Device child folders depend on shared root payloads,
recipes and source files and are not standalone bundles. Use `save(gate; ...)`
or `save(pulse; name=..., ...)` to make a standalone bundle. A standalone gate
preserves its object and provenance, but references to an external owning-device
recipe remain external and require the owning recipe or device to build; a
calibration snapshot does not synthesize a live device. Save a detached gate to
include its current model definition in the standalone bundle.

Unknown schemas, codecs, operations, corrupt files, path traversal, symlinks and
unsupported metadata are rejected. Nothing is silently dropped or restored by
parsing printed symbolic expressions. Sparse/dense arrays, quantum dimensions,
construction-basis H/operators/products, tracked labels and selected propagation
columns are retained. Different resolved operating points keep independent
parameters/models even when their symbolic definition records are shared.

The schema is versioned separately from the package release. Existing native JLD
objects remain version-sensitive; old DeviceModel/DeviceGate folders are not
silently accepted or automatically migrated. `save_pulse(path,
result.recipe.controls[i].pulse)` saves only a pulse: it does not include the
calibration coordinates, link mapping, model provenance or duration policy.

FloquetBasis, FloquetSweep, AvoidedCrossingFit and ResonanceResult can also be attached explicitly. Their records contain data only; loading does not evolve a periodic drive, track modes or refit a crossing. A loaded basis requires an explicitly supplied Hamiltonian/params for new micromotion samples.

Pulse record version 2 distinguishes normalized Envelope/shape/region identifiers
from v1 physical-time shapes. V1 pulse records restore through bounded compatibility
adapters, preserving physical widths, off-center Gaussian positions and callback
conventions. They do not gain inferred regions or adopt normalized stretching.
Unknown versions and unexpected fields are rejected. New custom callbacks use
`f(parameters,u)` and portable bundles still require registered callable codecs.

## Operator functions and older folders

Schema 4 stores builtin operator functions by fixed library IDs and one default
`Component.dimension`. Generator dictionary entries are ordinary functions called
as `function(effective_dimension)`. Custom functions and closures need explicit
IO codecs; arbitrary closures are not automatically portable, and captured
external mutable state is not frozen.

Schemas 1–5 remain readable. Schemas 1, 2, and 3 are upgraded from verified records without generating matrices.
Legacy per-operator defaults are resolved in each saved physical context and
materialized on recipes where needed. Shared recipe records under different
contexts retain their own effective cutoffs. Legacy builtin kwargs, which those
functions ignored, can be discarded. Nonempty custom generator kwargs, missing
context for implicit dimensions, ambiguous defaults, or opaque legacy codecs
produce an actionable error: supply an explicit cutoff or adapt the configured
factory to a one-argument function and resave with the older environment.
Legacy standalone numerical model/evolution artifacts with implicit recipe cutoffs
need their own captured physical context or an explicit cutoff; current device
defaults cannot establish their historical basis.
Loading does not rewrite the folder; saving writes schema 6 with new content IDs.

## Recipe-owned inputs and migration reports

Component `parameters` remain idle defaults. Device-wide and interaction-owned
value repositories have been removed; numerical values belong in the owning
recipe's `parameters` or a build call. `device.variables` discovers full symbolic
input names. `device.parameters` groups each effective value (or `missing`) with
plain `(source, path, node)` locations across current recipes, nested gates,
calibration snapshots, typed model/evolution artifacts, and derived map baselines.
Unused declarations have empty usage maps. These are independent read snapshots,
not editable default repositories or stored caches.

Schema 4 migration materializes removed old defaults in their owning recipes,
keeps explicit and historical build assignments, and creates gate-owned endpoint
copies for gate-only inputs. Saved contexts remain independent of current device
values. Stored numerical arrays are preserved; unavailable old evolution gate
baselines can remain `missing` in inventory without invalidating propagators.

```julia
report = NamedTuple[]
restored = load_device("devices/my_device"; migration_report=report)
```

The optional report records dropped unused defaults and unavailable historical
baselines. Without a report vector, loading emits one informational summary only
when such notices exist. Loading never rewrites the folder; a subsequent save
writes schema 6 and regenerates content IDs. Custom codecs and bundled-source
consent retain their existing requirements.
