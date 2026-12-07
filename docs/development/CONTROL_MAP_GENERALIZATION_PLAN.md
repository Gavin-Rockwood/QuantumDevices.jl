# Generalize static control maps

**Status: unified-map removal complete; focused validation passed with one known baseline inventory failure.**
This record describes voltage conversion to absolute normalized flux through
sampled data, a polynomial, or a user supplied static response. It preserves gate
routing and captured recipes. The user superseded the original compatibility
decision on 2026-12-06: remove the affine/tabulated Julia types entirely and use
`ControlMap` throughout. Removal validation is recorded below. This record
does not authorize expensive model runs.

## Architecture audit before implementation

The audit covered `src/control_maps/`, recipe snapshot storage, gate routing and
compilation, and device/object persistence.

| Boundary | Audited behavior and implication |
| --- | --- |
| `control_maps/control_maps.jl` | `AbstractControlMap` supplies axes, content equality/hash, owned-copy dispatch and output ownership validation. Unknown subtypes require an explicit `_copy_control_map` method. |
| `AffineControlMap.jl` | Scalar and matrix responses; coefficient and axis tuples encode lengths in types. `map_values` and compiled callbacks do not enforce declared bounds; `check_control_map` does. |
| `TabulatedControlMap.jl` | Scalar piecewise linear response, at least two strictly increasing voltage knots, finite data, and errors outside support. Knot counts enter concrete types. |
| `recipes/control_maps.jl`, `snapshot_storage.jl` | Captured maps pass through `_copy_control_map`. `RecipeVector` and `RecipeArray` provide owned, read-only collection interfaces without lengths in types. `freeze_recipe_value(::Function)` retains identity and does **not** freeze captures. |
| `gates/recipes/routing.jl` | Groups controls by map, orders them by `inputs`, requires exactly one control per input and rejects direct/mapped or mapped/mapped physical output overlap. All outputs must belong to the selected physical endpoint. |
| `gates/recipes/numerical.jl`, map `evaluation.jl` | Compilation composes pulse waveforms once per output through `_compile_control_map_row`; runtime callbacks receive `(p,t)`. Map response itself is static. |
| `frequency_conversion.jl` | Frequency measurement inversion and optional numerical checks prepare a tabulated voltage-to-flux definition. Runtime interpolation does no inversion or model work. |
| `io/device/control_maps.jl` | Affine and tabulated records have explicit kind and version 1. Unknown maps use registered custom codecs. |
| `io/device/{objects,tree,storage,codecs}.jl` | Typed `save` hooks recursively create owned nodes in one bundle writer. Object preparation precedes transactional writes. Custom code requires a codec and, when source inclusion is needed, explicit source registration and trusted loading. |

Units remain volts to absolute `Phi/Phi0`. Hamiltonian frequency and evolution
conventions are unaffected. Map outputs remain atomic symbolic parameter identities,
not strings or relative flux increments.

## Approved public interface

`ControlMap{R} <: AbstractControlMap` uses a common named-axis declaration and
one response object `R`. It supports sampled and callable construction. The
following signature sketch records the supported API; it is not a runnable cell:

```julia
ControlMap(name::Symbol; input, output, points, values,
    interpolation=:linear, extrapolation=:error,
    input_bounds=nothing, output_bounds=nothing, metadata=(;), derivation=nothing)

ControlMap(name::Symbol, f; input, output, parameters=nothing,
    input_bounds=nothing, output_bounds=nothing, metadata=(;), derivation=nothing)

ControlMap(name::Symbol, f; inputs, outputs, parameters=nothing,
    input_bounds=nothing, output_bounds=nothing, metadata=(;), derivation=nothing)

PolynomialResponse(coefficients)
```

The following supported examples continue a setup with a previously declared
flux-tunable qubit `q`:

```julia
sampled = ControlMap(:line; input=:voltage, output=q.variables["flux"],
    points=[-0.2, 0.0, 0.2], values=[-0.1, 0.0, 0.1])
polynomial = ControlMap(:line, PolynomialResponse([0.0, 0.5, 0.02]);
    input=:voltage, output=q.variables["flux"], input_bounds=(-0.2, 0.2))
linear_response(x, parameters) = parameters[1] + parameters[2] * x
functional = ControlMap(:line, linear_response;
    input=:voltage, output=q.variables["flux"], parameters=[0.0, 0.5])
```

- The scalar and plural function signatures are keyword forms of one Julia method;
  keywords do not dispatch. Normalize and validate both forms inside that method.
  Scalar callables implement `f(x, parameters)::Real`; vector callables implement
  `f(input_vector, parameters)::AbstractVector`. `parameters` is always passed,
  including when it is `nothing`. Scalar and plural keywords cannot be mixed.
  Pass vector inputs through owned read-only storage so callables cannot mutate
  caller waveform values; never share mutable scratch across concurrent callbacks.
- Sampled v1 supports one input and one output, linear interpolation only, and
  `extrapolation=:error` only. Reject unsupported strategies explicitly. Defer
  multidimensional sampling and other interpolation methods to separate work.
- `PolynomialResponse` uses ascending coefficients, `c₀ + c₁*x + c₂*x^2 + …`,
  evaluated by Horner's rule. Require a nonempty finite real coefficient vector;
  a one-coefficient constant polynomial is valid. Its callable method accepts
  `(x, nothing)`; reject extra parameters rather than silently ignore them.
- Existing external fits enter as callable adapters or polynomial coefficients.
  This feature does not fit data, choose polynomial degree or optimize parameters.

`ControlMap` owns ordered input/output vectors, its response, optional bounds,
frozen metadata, optional derivation and the existing fixed unit symbols. Numeric data must not encode
sample count, polynomial degree, axis width or parameter count in type parameters.
Specializing on the response/callable type is appropriate.

Use a small internal owned vector following `RecipeVector`'s storage/access pattern
for new map axes and data. The existing snapshot types are included after control
maps; avoid moving recipe includes or creating a dependency cycle merely to reuse
that type. Reconsider sharing storage only if the implementation audit demonstrates
a small, independent common include. Public properties must not expose writable
backing arrays; normal Julia `getfield` access is not a security boundary.

## Evaluation, ownership and compatibility decisions

Construction validates axes, shape, finite numeric payloads, bounds and supported
callable ownership. It performs no model construction, fitting or speculative
function evaluation. A function can fail on evaluation; preparation diagnostics
validate explicit requested points without claiming continuous domain coverage.

New maps enforce finite real inputs, exact input width, declared input bounds,
response shape, finite real outputs and declared output bounds on **every**
`map_values` call and compiled runtime call. Reject booleans and symbolic numbers
as numeric payloads consistently with `_map_real`. Public
`map_values(::ControlMap, ::Tuple)` always returns an ordered `Tuple`, including a
one-element tuple for scalar maps. Validate and copy vector response results, then
convert to that tuple at return. Tuple arity at evaluation/compiler boundaries is
allowed; stored sample and coefficient lengths remain absent from types. Sample support is always
enforced, including endpoints; bounds cannot permit extrapolation and values are
never clipped. Scalar bounds accept `(lo,hi)`; plural bounds contain one such pair
per axis. Require finite ordered endpoints and inclusive comparisons.

Functions must be pure and deterministic. They receive no time, solver state or
mutable working-device context. Explicit parameters are `nothing` or an owned
read-only finite numeric vector. Prefer named functions and immutable callable
structs. A map-specific callable validator must inspect captured fields recursively
and reject mutable hidden state, including captured mutable arrays; do not use
`freeze_recipe_value(::Function)` as proof of ownership or promise to reconstruct
arbitrary closures. Supported immutable scalar/tuple data and approved owned
storage can be accepted. Access to mutable globals cannot be proved safe through
capture inspection: document that responsibility and do not claim complete purity
verification. Unsupported capture ownership fails at construction when detectable.

Snapshots preserve the accepted response definition and copy owned data as needed.
Equality/hash compare axes, numeric content, bounds, metadata and response kind;
functions use conservative code identity plus explicit parameters, never inferred
mathematical equivalence. Distinct implementations that happen to return equal
values need not compare equal. Content-based hashes must work without executing
response code; hash equality alone never proves model reuse compatibility. Portable
custom responses need codec-defined stable identity/version and source fingerprint
where applicable, with a conservative reuse failure when identity cannot be proved.

The original decision to retain separate affine/tabulated Julia types and advisory
bounds is superseded by the user's 2026-12-06 removal request. `ControlMap` is the
only built-in map representation. Linear responses use a callable or
`PolynomialResponse`; tables use `points` and `values`. Every map enforces declared
bounds during public and compiled evaluation, including maps restored from older
records. No compatibility constructors or old concrete Julia types remain.

Compilation initially evaluates the complete pure response for each output row,
then selects that row. This preserves existing compilation contracts and avoids a
cache keyed by solver time, which can be wrong across parameter changes or solver
retries. Measure vector allocation and repeated multivariate evaluation before
considering a separate optimization. Routing currently stores map groups with
`Tuple` controls: explicitly collect the ordered waveforms/controls to tuples at
that boundary so new vector axes do not accidentally change routing container types.

`flux_map_from_frequency` returns a sampled `ControlMap` using the existing
preparation algorithm. The explicit `derivation=nothing` constructor keyword and
field preserve its captured provenance independently of `metadata`.

## Target files and function contracts

The rows below preserve the approved implementation contracts. Internal names
may differ from this design sketch; source defines their final signatures.

| File / signature | Purpose, inputs and output | Callers, side effects, validation and tests |
| --- | --- | --- |
| `src/control_maps/storage.jl`: `_MapVector(values)` | Own copied vector storage with read-only indexing and copy-returning public backing access. Length independent type. | Map/response constructors; allocates owned data only. Mutation isolation and varying-size type tests. |
| `src/control_maps/responses.jl`: `_SampledResponse(points, values; interpolation, extrapolation)` | Own scalar knots/values and supported strategy. | Sampled constructor; matching lengths ≥2, increasing finite points, finite values, supported symbols. Knot and support tests. |
| Same: `PolynomialResponse(coefficients)`, `(r::PolynomialResponse)(x, ::Nothing)` | Own coefficients; return scalar Horner evaluation. | User function-form constructor and evaluator; constructor finite/nonempty checks; analytical polynomial tests. |
| Same: `_FunctionResponse(f, parameters; scalar)` and `_validate_map_callable(f)` | Capture supported static callable and owned explicit parameters; record scalar/vector convention. | Function constructors; no function execution; reject hidden mutable fields and malformed parameters. Capture and mutation tests. |
| `src/control_maps/ControlMap.jl`: public `ControlMap` constructors above | Normalize scalar/plural declarations, own axes/response/bounds/metadata; return `ControlMap{R}`. | Users, IO restoration; no registry edits or numerical work. Axis uniqueness, symbolic outputs and mixed-keyword tests. |
| `src/control_maps/evaluation.jl`: `_evaluate_map_response(response, inputs)` | Evaluate scalar sampling, polynomial adapter or function; validate/copy vector outputs for ordered tuple return. | New map evaluator; response code runs here, with no package-owned mutation. Analytical and shape/error tests. |
| Same: `map_values(map::ControlMap, values::Tuple)` | Return an ordered `Tuple` of physical outputs with all new-map domain checks. | Public use, diagnostics and compiled rows; no mutation; finite/width/bounds/support tests. Add an `AbstractVector` forwarding overload only if an actual caller needs it. |
| Same: `check_control_map(map::ControlMap, values::Tuple)` | Delegate to the strict evaluator without duplicate function execution. | Existing diagnostics; same failures and result as `map_values`. All built-in maps use the strict evaluator. |
| Same: `_compile_control_map_row(map::ControlMap, row::Int, waveforms::Tuple)` | Compose ordered voltage waveforms, checked response evaluation and output selection; return `(p,t)->value`. | Gate numerical compilation; validate row and waveform width before runtime. Direct-physical comparison and runtime domain tests. |
| `src/control_maps/control_maps.jl`: `_copy_control_map(::ControlMap)`, `_control_map_content(::ControlMap)` | Preserve owned response snapshots and conservative content identity. | Recipe capture, merge and compatible reuse; no response execution. Copy/hash/reuse tests. Include storage/responses/new type in dependency order. |
| `src/gates/recipes/routing.jl`: `_prepare_control_routes(...)` | Preserve exactly-once input routing and physical ownership with vector map axes. | Preparation and diagnostics; no registry mutation. Missing/duplicate controls, mixed maps and crosstalk tests. |
| `src/io/device/control_maps.jl`: `_control_map_record(::ControlMap,w,path)`, `_restore_control_map(d,r,path)` | Encode/decode new response kinds and explicit versioned fields; restore through validated constructors. | Existing domain codec; writer collection only, no response execution. Numeric/custom round trips and malformed records. |
| `src/io/device/objects.jl`: `save(map::AbstractControlMap; name=map.name, path=pwd(), overwrite=false, code_sources=Dict(), native_checkpoint=false)` | Save standalone named folder via `_save_object_bundle`; return normalized absolute directory. | Public users; transactional filesystem write only after successful preparation. Standalone and rollback tests. |
| Same: `save(map::AbstractControlMap, context::BundleWriter; path)`, `_encode_save_family(map,writer,path)`, `_saved_kind(::AbstractControlMap)` | Write map node using `_control_map_record`, recursively through existing context; kind `control_map`. | Standalone root and owned recipe fields; no model build. Node kind/reference validation and nested-load tests. |
| `src/QuantumDevices.jl` | Export `ControlMap`, `PolynomialResponse`; retain existing exports. | Package loading/docstrings; include-order and API coverage checks. |

Update node-kind allowlists wherever manifest/storage validation requires them;
read writer and reader together before implementation. Keep existing gate folder
layout and child naming policy; new map nodes use the existing generated child
paths rather than redesigning gate persistence.

## Persistence and trust

The implementation uses control-map records with `kind="general", version=1` and
common fields and explicit sampled/polynomial/function response tags and versions.
Sampled and polynomial records contain ordinary numeric arrays and metadata; they
load without user code. Function records encode their callable through the existing
`register_io_codec!` protocol plus explicit numeric parameters. Unsupported callable
serialization fails during bundle preparation, before the destination transaction
commits; being callable in memory does not imply it can be saved.

`code_sources` supplies declared source payloads; it does not serialize an arbitrary
closure. Source-dependent loading retains `allow_code=true` opt-in, source digests,
codec version checks and existing path validation. A codec for a named function or
immutable callable must reconstruct the declared definition and validate ownership;
never persist compiled waveform closures or captured solver state.

Read older affine/tabulated version-1 records through translation to `ControlMap`;
preserve their numeric response and derivation while enforcing declared bounds.
The container retains schema 6 and exact supported-schema checks. These additions
extend kind/tag dispatch and node kinds without changing container semantics.
Older package readers must reject an unknown new map/node kind clearly. Do not
claim forward compatibility. New readers must load existing saved bundles without
requiring a bundle rewrite.

## Scope and approved implementation sequence

Exclude a general units system, time/filter responses, multidimensional sampled
interpolation, a fitting framework, new dependencies, map-parameter calibration
paths and broad snapshot refactors.

1. Review this design against active map, recipe, gate and IO callers. Fix storage
   ownership and callable identity decisions before implementation.
2. Add owned storage, responses and the constructors/evaluator. Remove separate
   affine/tabulated Julia types and migrate active callers/tests to `ControlMap`.
   Add exports and public docstrings.
3. Integrate snapshot identity and gate routing/compilation. Compare mapped and
   direct physical controls using small deterministic fixtures.
4. Add response records and standalone/recursive save hooks; audit container/node
   validation and rollback before changing any schema policy.
5. Update `docs/src/user_guide/control_maps.md` and canonical API reference with
   sampled, polynomial and external-fit examples, strict-domain behavior and trust
   requirements. Preserve current guide edits. Keep notebook use to constructing
   the map and existing routing calls; no notebook plumbing is required.
6. Run focused checks, then core package tests. Translate older saved map records
   when loading; no bundle rewrites or expensive optimization/evolution accompany
   migration.

## Validation and acceptance

Removal results and earlier generalization results are recorded separately below;
the earlier full-core run still has the documented baseline suite issues.

| Contract | Required evidence |
| --- | --- |
| Numerical response | Sampled knot exactness and linear interiors; constant/linear/quadratic Horner values; equivalent function/parameter results over explicit test points. |
| Domain and shape | Inclusive endpoints, sampled-support errors, declared bounds on new maps in public/runtime calls, finite-real rejection, callable exceptions, wrong output widths and invalid strategy errors. Enforce strict bounds on migrated saved records too. |
| Physical integration | Small analytical Hamiltonian coefficient comparison between mapped voltage and direct absolute flux; one small controlled evolution only when needed for implementation validation. No extra `2π` conversion. |
| Multivariate routing | Two voltage inputs producing coupled flux outputs; declared axis order, one-control-per-input requirement, output collisions and endpoint ownership. |
| Snapshots and reuse | Mutating original arrays/parameters leaves capture unchanged; unsafe captures rejected; equal definitions merge; different functions/parameters reject unsafe reuse; equality and hashing do not execute callables. |
| Storage scaling | Different sample/degree/axis lengths share corresponding storage types; no table length in new concrete types. Measure callback allocations and multi-output repeated evaluation without introducing a performance framework. |
| Persistence | Sampled/polynomial standalone and nested round trips; custom codec plus trusted source in a fresh Julia process; default refusal to execute code; unsupported closure precommit failure; overwrite rollback; old fixtures load; older/unknown kind rejection. |
| Documentation | Approved signatures implemented consistently, exports/docstrings linked, source-vs-generated-page rules followed, no unrelated edits. |

Extend `test/control_maps.jl`, `test/io/objects.jl`, `test/io/sources.jl` and
`test/io/transactions.jl` as appropriate; register any new test file explicitly in
`test/runtests.jl`. Implementation validation should use the documented core
`Pkg.test(test_args=["core"])` entry point after focused tests. A full suite is
appropriate only if broader integration changes warrant it.

Prior generalization validation recorded on 2026-12-05 (before old-type removal):

- All 88 new feature checks passed (46 + 18 + 16 general-map checks and 8 portable
  custom-code persistence checks); all 223 control-map checks passed.
- Core completed with 5,394 passes, 5 failures and 1 error
  (`/tmp/qd_control_maps_core.log`). An unchanged-HEAD comparison reproduced
  the same 5 failures and 1 error with 412 passes
  (`/tmp/qd_control_map_baseline.log`), confirming the package loaded from the
  baseline directory. Matching locations/types were `symbolics/parameters.jl:72`,
  `device/parameter_inventory.jl:38`, `recipes/validation.jl:89`,
  `model/composites.jl:101` and `:110`, and `display/models.jl:227`.
  The full core suite is not green; these issues predate this implementation.
- The guide's six workflow cells, polynomial/parameterized scalar alternatives
  and multivariate example passed with a finite 3×3 Hamiltonian and expected
  flux values. Local links and `git diff --check` passed.
- Warmed callback allocations measured 208 bytes/call for the scalar response
  and 576 bytes/call for the multivariate response.

Unified-map removal validation recorded on 2026-12-06:

- Focused gate-registration, control-map and general-map checks passed 364/364.
- Inventory checks recorded 54 passes and the known baseline failure at
  `device/parameter_inventory.jl:38`.
- Static source/export review confirmed the documented `ControlMap` constructor,
  `derivation` keyword, and exports for `ControlMap`, `PolynomialResponse`,
  `map_values` and `check_control_map`. Authored guide/reference pages contain no
  removed type names; historical audit rows above retain their original context.
- The attempted guide execution/docstring audit was interrupted without a result.
  The unchanged runnable cells passed on the earlier revision, as recorded above;
  no fresh execution or runtime docstring-audit pass is claimed for removal.

No frequency inversion or full documentation build was run.
