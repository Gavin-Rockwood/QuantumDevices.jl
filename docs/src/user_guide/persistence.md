# Saving and loading objects

Save a working device or supported standalone object and reload it in a new
session. This task assumes [gate recipes](gate_recipes.md); see
[registration and detachment](gate_ownership.md) when sharing a model definition.
The result is a verified folder bundle, not a new build or simulation.

Run cell 1, then either or both independent branches. This standalone flow
is an alternative to the executable examples below. Its fresh temporary parent
avoids reusing an existing save destination. The branches write separate bundle
roots and load from their own returned paths; loading reconstructs objects
without a model build or evolution.

```@raw html
<div class="qd-code-flow">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>1. Create a registered gate and a temporary parent</h3>
```

```julia
using QuantumDevices

device = QuantumDevice(
    :saved_device)
q = add_component!(
    device,
    make_qubit(:q;
        frequency=1.0))
model_recipe = Recipe(
    device, [q]; name=:idle)
gate = QuantumGate(
    :idle_half,
    GateRecipe(model_recipe;
        duration=0.5))
add_gate!(
    device, (:idle, :half),
    gate)
parent = mktempdir()
```

```@raw html
</section>
```

```@raw html
<div class="qd-code-flow__arrow" aria-hidden="true">↓</div>
```

```@raw html
<div class="qd-code-flow__branches">
```

```@raw html
<section class="qd-code-flow__cell">
<h3>A. Save and reload the device</h3>
```

```julia
folder = save(device;
    path=parent)
restored =
    load_device(folder)
```

```@raw html
</section>
```

```@raw html
<section class="qd-code-flow__cell">
<h3>B. Save and reload an independent gate</h3>
```

```julia
independent = detach(
    device, gate)
gate_folder = save(
    independent; path=parent)
loaded_gate =
    load(gate_folder)
```

```@raw html
</section>
```

```@raw html
</div>
```

```@raw html
</div>
```


## Save and reload a device

This complete example writes a small device to a temporary parent directory.
`save` returns the absolute bundle path, including the device-name directory.

```@example persistence
using QuantumDevices
device = QuantumDevice(:saved_device)
q = add_component!(device, make_qubit(:q; frequency=1.0))
model_recipe = Recipe(device, [q]; name=:idle)
gate = QuantumGate(:idle_half, GateRecipe(model_recipe; duration=0.5))
add_gate!(device, (:idle, :half), gate)
parent = mktempdir()
folder = save(device; path=parent)
restored = load_device(folder)
restored_gate = get_gate(restored, (:idle, :half))
@assert restored_gate.recipe.duration == 0.5
(basename(folder), restored_gate.name)
```

The output is `("saved_device", :idle_half)`. Loading restores the registered
working gate and its named model definition. It does not build a model, calibrate
a gate or evolve states. Captured calibration models are saved for replay;
ordinary numerical models and evolution results are included only when explicitly
attached with `attach_artifact!`.

## Save a standalone gate or pulse

This block continues the device example. Detaching embeds the current model
recipe so the standalone working gate does not depend on its old registry name.
The detached copy still requires a compatible device context for a new build;
it does not synthesize a live device from historical calibration provenance.

```@example persistence
independent = detach(device, gate)
gate_folder = save(independent; path=parent)
loaded_gate = load(gate_folder)
@assert loaded_gate.recipe.model_recipe isa Recipe
pulse = Pulse(Constant(; duration=1.0); amplitude=0.1)
pulse_folder = save(pulse; name="drive", path=parent)
loaded_pulse = load(pulse_folder)
@assert loaded_pulse.amplitude == pulse.amplitude
(basename(gate_folder), basename(pulse_folder))
```

The folders are `idle_half/` and `drive/`. `load` returns the saved root object's
type; `load_device` additionally requires a device root. Child fragments of a
bundle share its root pools and are not independently loadable: use a public
`save` call for a standalone bundle.

## Choose the destination and overwrite policy

`save(device; path=pwd())` writes to `path/device.name/`, and `save(gate;
path=pwd())` writes to `path/gate.name/`. Pulses, envelopes, pulse recipes and
gate recipes require a name, for example `save(pulse; name="drive",
path="exports")`.

Supported save families use their existing public `save` methods;
recursive records share the root bundle's pools and one transaction. A model
recipe can be saved directly with `save(recipe; path="recipes")`; its name is
the default folder name, and `load` restores the recipe.

Recipe names survive
copies, drafts, detachment and loading; older nameless records receive a generated
name. Load any
saved root object with `load(folder)`, or use `load_device(folder)` when a
device is required.

For an exact destination, the legacy
`save_device(folder, device; ...)` uses the same writer. The file-oriented
`save_pulse` and `load_pulse` APIs remain unchanged.

Common save/load options:

- `path=pwd()`: parent directory; the object name adds the final folder.
- `overwrite=false`: reject an existing destination; set `true` to replace it.
- `code_sources=Dict()`: explicitly bundle authored codec source.
- `allow_code=false`: do not execute bundled source on load.
- `native_checkpoint=false`: omit native optimizer objects on save.
- `load_native=false`, `trusted_native=false`: require both opt-ins for native load.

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
`dependencies`; dependencies are package names, optionally `Name=exact.version`.

Missing packages or mismatched explicit versions fail without installation. Only declared contained files are bundled.

Load with
`load(folder; allow_code=true)` to include the named module entrypoint in
`Main` and register its codecs automatically. This executes arbitrary Julia code
in your process; it is not a sandbox.

No packages are installed automatically. Identical registered module/source content is reused; conflicting content or an
unknown existing `Main` module requires a fresh session or another module name.

All source descriptors and native checkpoint prerequisites are validated before
source execution. Effects of user code on global or external state cannot be
rolled back.

Loaded source bytes are retained so another save can re-bundle them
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

A bundle stores shared definitions and numerical bytes once:

- `device.yaml`: root manifest with format/schema, registry paths and file digests.
- `definitions/device.yaml`: physical context.
- `recipes/<content-id>.yaml`: deduplicated recipe nodes.
- `gates/<registry-key>/gate.yaml`: gate records and pulse fragments. Nested paths
  retain their structure; the gate name adds no directory level.
- `payloads/arrays.jld2`: primitive numerical bytes in little-endian order.
- Separate directories: custom source and optional native checkpoints.

Gate IDs are local manifest references and distinguish gates with identical
names. Aliases share the first record visited in sorted registry-path order.
Registered recipe names may share a saved node; embedded captures remain embedded.
Working definitions and historical snapshots stay independent after loading.

Child folders depend on root payloads, recipes and source files. They are not
standalone bundles; call `save` separately for independent use. A standalone gate
preserves provenance but keeps external owning-device references external.
Save a detached gate to embed its current working model recipe.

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

## Symbolic expressions and older folders

Schema 7 stores the expression tree with explicit scalar values, physical
or scoped operator references, typed identities, adjoints, powers and
supported operations. Loading reconstructs native SymbolicQuantumTheory
expressions without parsing display text or running operator generators.
The reader converts the older symbolic tuples in schemas 1–6 as it loads
them. In an older expression such as `n - 1`, the scalar shift becomes
an identity on the operator's space.

Recipe-scoped operator references are portable. An expression bound directly
to an external SQT `QAlgebra` cannot yet be saved because its algebra
declaration would be lost.

For a [recipe procedure](recipes.md#Mix-symbolic-and-numerical-steps), the
bundle stores the SQT declaration, ordered systems, explicit bindings, mode
and recorded assumptions. A saved numerical model also carries the input
formula, result, shorthand definitions and step history for each derived
stage. Loading leaves the procedure dormant. Call `replay_derivation(model)`
to repeat the top-level symbolic step and check `.matches` and
`.environment_matches` separately. The replay leaves the saved model intact.

When you save a built model, each resolved step keeps its symbolic
Hamiltonian, operator matrices and complete products in its own basis.
This can make a saved model larger than the size of its final retained
basis suggests. Older model records restore the assignments they contain.
An upstream record that saved only its definition and parameters has no
matrices to restore. Rebuild from the recipe to obtain those assignments.

Recipes created with `@model_recipe` save the resulting declaration tree.
You can load the tree and replay its steps in another Julia session
without defining the factory again. If a restored gate refers to a
registered model by name, pass the restored device when reusing its
model with `make_hamiltonian(model, gate.recipe; device=restored_device)`.

Use data for external bindings, such as symbolic variables or scalar
relations. External functions and custom executable objects cannot be
captured as procedure bindings.

Physical inputs must be finite real numbers. The reader converts a finite
legacy input such as `2.0 + 0im` to `2.0` and records the conversion in
the migration report. If a legacy input has a
nonzero imaginary part, use the older environment to split it into two
real inputs and update the coefficient to `a_re + im*a_im` before migration.
Complex constants in coefficients and complex matrix entries remain supported.

## Operator functions and older folders

Schema 4 stores builtin operator functions by fixed library IDs and one default
`Component.dimension`. Generator dictionary entries are ordinary functions called
as `function(effective_dimension)`. Custom functions and closures need explicit
IO codecs; arbitrary closures are not automatically portable, and captured
external mutable state is not frozen.

Schemas 1, 2, and 3 are upgraded from verified records without generating matrices.

Legacy per-operator defaults are resolved in each saved physical context and
materialized on recipes where needed. Shared recipe records under different
contexts retain their own effective cutoffs.

Legacy builtin kwargs, which those
functions ignored, can be discarded. Nonempty custom generator kwargs, missing
context for implicit dimensions, ambiguous defaults, or opaque legacy codecs
produce an actionable error: supply an explicit cutoff or adapt the configured
factory to a one-argument function and resave with the older environment.

Legacy standalone numerical model/evolution artifacts with implicit recipe cutoffs
need their own captured physical context or an explicit cutoff; current device
defaults cannot establish their historical basis. Loading leaves the original
folder intact. Saving writes schema 7 with new content IDs.

## Recipe-owned inputs and migration reports

Component `parameters` remain idle defaults. Legacy mutable device-wide and interaction-owned
value repositories have been removed; the current `device.defaults` is a derived
read snapshot of component and interaction declarations.

Explicit operating-point values belong in the owning
recipe's `parameters` or a build call. `device.variables` discovers full symbolic
input names.

`device.parameters` groups each effective value (or `missing`) with
plain `(source, path, node)` locations across current recipes, nested gates,
calibration snapshots, typed model/evolution artifacts, and derived map baselines. Unused declarations have empty usage maps.

These are independent read snapshots,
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
writes schema 7 and regenerates content IDs. Custom codecs and bundled-source
consent retain their existing requirements.

For exact supported object families and codec signatures, see the
[persistence reference](../reference/persistence.md).
