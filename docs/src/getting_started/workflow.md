# How the workflow fits together

The package has three main layers: **physical definitions**, **numerical captures**,
and **results**. A `QuantumDevice` owns physical components and editable registries;
a model `Recipe` selects what to construct. A `GateRecipe` adds controls and driven
terms, while a `QuantumGate` holds that working recipe and optional calibration.

## Define, build, evolve, inspect

```mermaid
flowchart TD
    accTitle: Model construction and gate evolution
    accDescr: Model build and gate build are separate entry points. Gate evolution is followed by measurement projection.
    subgraph model_build[Model build]
        model_inputs["QuantumDevice + Recipe"] -->|"build(device, recipe)"| model[NumericalModel]
    end
    subgraph gate_build[Gate build and evolution]
        pulses["Pulse → Control"] --> definition["GateRecipe: model definition + controls + terms"]
        definition --> gate[QuantumGate]
        gate -->|"build(device, gate)"| prepared["PreparedGate: captured reference model"]
        prepared -->|"evolve(prepared)"| result[GateEvolution]
        result -->|"gate_matrix / unitary / idle_phases"| outputs["Matrices, phases, leakage analysis"]
    end
```

The two `build` calls above are separate entry points. Building a gate assembles
its reference model and the complete operator products its driven terms require;
it does not automatically reuse a separately built `NumericalModel`.

```julia
idle = Recipe(device, components; name=:idle)
idle_model = build(device, idle)

# controls contains Control objects pairing physical variables with pulses.
definition = GateRecipe(idle; controls=controls, terms=terms)
gate = QuantumGate(:X, definition)
prepared = build(device, gate)
result = evolve(prepared)
M = gate_matrix(result; states=computational_states)
```

This sketch assumes the physical components, controls, terms and output states
have already been defined. Follow the [quickstart](quickstart.md) for a runnable
example. Propagation uses the full retained model space; projecting the result
selects what you measure, including any loss into states outside that selection.
Built-in `evolve` handles the conversion from frequency units to angular units.

[Calibration](../user_guide/calibration.md) branches from a gate definition:
`CalibrationProblem` → `solve` → `CalibrationResult`. A result captures a candidate
and optimizer status; it is not automatic proof of a successful calibration.

## Register to share; detach to copy

```mermaid
flowchart TD
    accTitle: Shared model recipes and independent captures
    accDescr: Registration extracts the model definition into a shared device registry. Detach copies the current definition. Earlier captures stay independent.
    embedded["QuantumGate with embedded model Recipe"] -->|"add_gate!(device, gate)"| registered["Registered working gate: model_recipe is a Symbol"]
    registered -->|"resolve model name"| shared["device.recipes: current shared definition"]
    registered -->|"detach(device, gate)"| independent["Independent gate copy with embedded definition"]
    shared -.->|"copy current definition"| independent
    captures["Earlier PreparedGate and calibration captures"] --> unchanged["Remain unchanged by working edits"]
```

```julia
add_recipe!(device, idle)       # optional explicit model registration
add_gate!(device, gate)         # default gate registry key is gate.name
model_name = gate.recipe.model_recipe
shared = device.recipes[model_name]
independent = detach(device, gate)
```

Registration extracts an embedded model definition into `device.recipes` and
changes the supplied gate's working recipe to refer to a `Symbol`. Equivalent
registered content is reused, so `model_name` can be an existing name. Conflicting
content at the embedded recipe's name is rejected. Omitting a model recipe name
generates a UUID stored as a `Symbol`; a descriptive name such as `:idle` is easier
to recognize. Recipe fingerprints filter candidates; registration also checks
complete equivalence.

Registered working gates resolve the current shared definition when built.
`detach` resolves that definition now and returns an independent copy without
removing or modifying the original. The copy embeds its model definition, but
building it still requires a device providing the physical components. Earlier
`PreparedGate` objects and calibration snapshots remain independent captures;
editing a working definition does not update them.

See [gate registration](../user_guide/gates.md#Register-and-share-a-model-recipe)
for details on gate-only parameter defaults and ownership.

## Reuse a model for simultaneous controls

```mermaid
flowchart TD
    accTitle: Compile simultaneous gates against a cached model
    accDescr: Compatible gates merge and compile against a cached idle model to form one simultaneous Hamiltonian, with the idle included once.
    gates["gate_1 + gate_2"] --> merged["Merged simultaneous definition"]
    merged --> compile["make_hamiltonian(idle_model, merged; device=device)"]
    model["Compatible idle_model: cached basis and products"] --> compile
    device["Owning device: resolve registered names"] --> compile
    compile --> hamiltonian["One H(t): idle once + both sets of drives"]
```

```julia
merged = gate_1 + gate_2
H = make_hamiltonian(idle_model, merged; device=device)
```

Here `H` is a Hamiltonian, not a `PreparedGate`. The device resolves registered
model names. Compilation reuses the captured basis and complete operator products;
it does not build a new numerical model. Basis choices, effective reference
assignments and defaults must be compatible. Missing products require an explicit
rebuild with the gate terms. A freshly edited shared definition therefore need
not be compatible with an older cached model.

The idle Hamiltonian appears once. Controls and additional terms are combined,
with the longer duration retained. Identical pulses on the same coefficient are
included once; conflicting pulses are rejected. Addition represents simultaneous
physical controls, not time concatenation or a circuit/sequence API. See
[simultaneous gates](../user_guide/gates.md#Merge-simultaneous-gates) and
[model construction](../user_guide/models.md).

## Save the device or an independent gate

```mermaid
flowchart TD
    accTitle: Device and detached gate bundles
    accDescr: Device saves use registry paths, independently of gate names. Detaching before standalone saving embeds the model definition.
    device["Device chip: gate X at registry path operations/x"] -->|"save(device; path)"| bundle["devices/chip/gates/operations/x/gate.yaml"]
    bundle -->|"load_device(folder)"| restored["Restored device and recipe registry"]
    device -->|"detach(device, gate)"| detached["Independent gate X with embedded model definition"]
    detached -->|"save(detached; path)"| standalone["gates/X/ standalone bundle"]
    standalone -->|"load(folder)"| loaded["Independent gate; device context needed to build"]
```

```julia
# Continue after registration above; device.name == :chip, gate.name == :X.
move_gate!(device, :X, (:operations, :x))
folder = save(device; path="devices")
restored = load_device(folder)
restored_gate = get_gate(restored, (:operations, :x))

standalone = save(detach(device, gate); path="gates")
independent = load(standalone)
```

`add_gate!(device, gate)` defaults to the key `gate.name`; an explicit key or tuple
path may differ. Here `move_gate!` moves the previously registered `:X` entry
without renaming the gate. The device bundle above stores the record at
`devices/chip/gates/operations/x/gate.yaml`. The gate's name does not add another
folder, and internal IDs such as `g1` are manifest references. Aliases of the same
gate share a record at the first registry path in sorted traversal order.

A device bundle includes its physical context, recipe registry and gate paths.
A detached standalone gate includes its current model definition, but needs a
physical device context for a new build. Device child folders rely on shared
bundle files and are not standalone exports. Loading restores saved objects;
it does not build models, run calibration or evolve states. See
[persistence](../user_guide/persistence.md) for the complete folder layout and
supported payloads.
