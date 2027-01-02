# Pkg.test() runs all coverage; core omits broader optimizer backend integrations.
length(ARGS) <= 1 || throw(ArgumentError("expected at most one test mode: core or full"))
const TEST_MODE = isempty(ARGS) ? "full" : only(ARGS)
TEST_MODE in ("core", "full") || throw(ArgumentError("test mode must be core or full (or omitted)"))

using Test
using QuantumDevices
import QuantumToolbox as QT
using LinearAlgebra
using LaTeXStrings
import Symbolics

# Shared helpers require the imports above and perform no work until called.
include("fixtures/models.jl")
include("fixtures/generator_records.jl")
include("fixtures/device_bundles.jl")
include("fixtures/gate_workflows.jl")

@testset "QuantumDevices" begin
    # Pulse definitions and physical parameter paths.
    include("gates/pulses/envelopes.jl")
    include("gates/pulses/analytic_shapes.jl")
    include("gates/pulses/symbolic.jl")
    include("gates/pulses/sequences.jl")
    include("gates/pulses/interpolation_flattops.jl")
    include("gates/pulses/paths.jl")
    include("gates/pulses/runtime.jl")

    include("symbolics/expressions.jl")
    include("symbolics/parameters.jl")
    include("components/components.jl")
    include("components/corrections.jl")
    include("components/transmons.jl")
    include("device/operator_registry.jl")
    include("device/interactions.jl")
    include("device/parameter_inventory.jl")
    include("device/recipe_parameter_views.jl")
    include("device/gate_registration.jl")
    include("control_maps.jl")
    include("control_maps_general.jl")

    # Captured definitions and numerical construction.
    include("recipes/declarations.jl")
    include("recipes/procedure_core.jl")
    include("recipes/macro.jl")
    include("recipes/free.jl")
    include("recipes/procedures.jl")
    include("recipes/recipe_workflows.jl")
    include("recipes/interactions.jl")
    include("recipes/snapshots.jl")
    include("recipes/validation.jl")
    include("model/construction.jl")
    include("model/symbolic_stages.jl")
    include("model/validation.jl")
    include("model/composites.jl")
    include("model/reductions.jl")
    include("model/construction_basis.jl")
    include("model/rebuild.jl")
    include("model/baked.jl")
    include("model/projection.jl")
    include("model/numerical.jl")
    include("model/scalars.jl")
    include("model/reference_vacuum.jl")

    include("gates/recipes/recipes.jl")
    include("gates/recipes/parameter_reconciliation.jl")
    include("gates/recipes/model_reuse.jl")
    include("gates/recipes/runtime.jl")
    include("gates/composition.jl")
    include("gates/evolution/evolution.jl")
    include("gates/evolution/vacuum.jl")
    include("gates/calibration/calibration.jl")
    include("gates/calibration/sciml.jl")
    if TEST_MODE == "full"
        include("gates/calibration/backend_integration.jl")
    end
    include("gates/calibration/runtime.jl")
    include("gates/calibration/results.jl")
    include("gates/calibration/parameterization.jl")

    include("display/models.jl")
    include("display/recipe_tree.jl")
    include("display/gates.jl")
    include("utils/tracking/tracking.jl")
    include("utils/tracking/seeded_tracking.jl")
    include("utils/tracking/parallel.jl")
    include("utils/tracking/overlap_buffers.jl")
    include("utils/tracking/dressed_states/dressed_states.jl")
    include("utils/tracking/dressed_states/options.jl")
    include("utils/tracking/dressed_states/parallel.jl")

    include("io/pulses.jl")
    include("io/device.jl")
    include("io/generators.jl")
    include("io/parameter_migration.jl")
    include("io/recipe_input_migration.jl")
    include("io/values.jl")
    include("io/expressions.jl")
    include("io/procedures.jl")
    include("io/sources.jl")
    include("io/safety.jl")
    include("io/transactions.jl")
    include("io/objects.jl")
    include("io/gate_workflows.jl")
    include("utils/floquet.jl")
    include("utils/spectral_tools.jl")
end
