# Development and documentation

Activate the repository root for package work. Keep the documentation environment
separate so tutorial-only dependencies do not become runtime dependencies.

Refreshing `Manifest.toml` changes the environment fingerprint used by native
checkpoints. Before refreshing, preserve the exact original project and manifest,
Julia version and package source for replaying old native checkpoints. Portable
loading retains fitted coordinates and a solution summary, without restoring the
native optimizer object.

After root dependency changes, refresh the local manifest before testing.

```sh
julia --project=. -e 'using Pkg; Pkg.resolve(); Pkg.instantiate(); Pkg.test()'
```

`Pkg.test()` activates test extras, including OptimizationOptimJL. Running
`test/runtests.jl` directly from the root environment does not activate those extras.
The root also retains OptimizationOptimJL and FiniteDiff for active local notebooks.

Literate belongs to the `docs` environment. Install development tools such as
Revise, JuliaFormatter and BenchmarkTools in a separate tooling project. Add any
optional packages used by custom code or historical `dev` sources explicitly to
that code's environment. Transitive dependencies are not an installation contract.

Authoring rules: [documentation style](https://github.com/Gavin-Rockwood/QuantumDevices.jl/blob/dev/docs/development/documentation-style/README.md).
Use the [project guide](https://github.com/Gavin-Rockwood/QuantumDevices.jl/blob/dev/docs/development/PROJECT_GUIDE.md) for package contracts.

## Build the site

From the repository root, set up the docs environment once:

```sh
julia --project=docs -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'
```

Install Node.js 20 or newer with npm, then build and preview:

```sh
julia --project=docs docs/make.jl
npm --prefix docs run docs:preview
```

- Executes Markdown examples, cheap tutorial waveform plots and doctests.
- Checks exported docstrings and generates Markdown.
- Runs `npm ci` and builds VitePress.
- Leaves deployment disabled by default.

 `DOCS_DEPLOY=true` enables deployment and is set only in the documentation
workflow; Documenter also checks the GitHub event before publishing.
For a production dev artifact without publishing, run
`DOCS_DEPLOY_LINKS=true julia --startup-file=no --project=docs docs/make.jl`.
This includes version-navigation scripts while leaving deployment disabled.

Stop `docs:dev` before any standalone Julia documentation build. Both write the
same generated pages and build directory; concurrent generation can race.
Use `docs:serve` or `docs:preview` to inspect a completed build without regeneration.

For live editing, run these commands from the repository root:

```sh
npm --prefix docs ci
npm --prefix docs run docs:dev
```

The active single-source tutorial scripts live in `docs/examples/tutorials`.
`docs/make.jl` generates their pages under `docs/src/tutorials` with Literate.
Full workflows are rendered as non-executing Julia; small explicitly named
`@example` waveform plots run during normal builds. Running either script directly
executes its original-size model, scans and calibration, so do so deliberately.
To execute both complete tutorials and embed every calibration, population and
Floquet figure, stop `docs:dev` and run:

```sh
DOCS_RUN_TUTORIALS=true julia --startup-file=no --project=docs docs/make.jl
npm --prefix docs run docs:preview
```

To execute only the transmon–resonator tutorial, use its exact basename:

```sh
DOCS_RUN_TUTORIALS=transmon_resonator_control DOCS_MARKDOWN_ONLY=true julia --startup-file=no --threads=4 --project=docs docs/make.jl
npm --prefix docs run docs:build
```

The other accepted basename is `tunable_coupler_control`. `true` (or `all`)
selects both tutorials; `false` (or `none`, the default) selects neither.

This runs the original-size models, long trajectories, scans and calibrations.
Each entire tutorial executes in its own Literate context. Its rendered code,
outputs and figures are cached independently under `docs/.execution-cache`, outside
`docs/build`. Subsequent full builds reuse current results and execute only missing
or stale tutorials. Cached pages contain ordinary code and output blocks, so
Documenter renders them without executing them again. Guide `@example` blocks and
doctests still execute normally; this cache covers only the two full tutorials.

Choose an execution mode explicitly when needed:

```sh
# Reuse current full tutorial results; execute missing or changed tutorials.
DOCS_RUN_TUTORIALS=true DOCS_EXECUTION=changed julia --startup-file=no --project=docs docs/make.jl
# Execute both complete tutorials, even when their cached results are current.
DOCS_RUN_TUTORIALS=true DOCS_EXECUTION=refresh julia --startup-file=no --project=docs docs/make.jl
# Preview available results without executing tutorials, guides or doctests.
DOCS_EXECUTION=preview julia --startup-file=no --project=docs docs/make.jl
```

`changed` is the default mode. `refresh` requires `DOCS_RUN_TUTORIALS=true` or
a tutorial basename and refreshes the selected tutorials. Preview selects full cached results even without that
flag, labels every tutorial **current**, **stale**, or **missing**, and shows source
without outputs when no complete result exists. Preview uses Documenter's draft
mode, skips all examples and doctests, and cannot deploy. A preview is an editing
artifact, not a validated production build.

Cache inputs and guarantees:

- Fingerprints include tutorial source, package `src`, both environments,
  dependency identities, Julia version, thread/environment settings and helpers.
- Checkout paths are normalized. External developed-package paths can make
  identities machine-specific; edits inside those dependencies require declared
  inputs or an explicit refresh.
- Declare extra source/data in `TUTORIAL_INPUTS` in `docs/make.jl`, relative to the
  repository root. This hashes contents; code must still resolve its input paths.
- Literate runs in a temporary output directory, including for `@__DIR__`.
  The current tutorials include no external source or data files.
- Inputs changing during execution reject the result. Failure preserves the last
  good cache for explicit preview and fails the full build.
- Successful generations commit atomically with Markdown/asset checksums.
  Old generations remain local; removing `docs/.execution-cache` clears them all.

Selecting full tutorial execution cannot be combined with `DOCS_DRAFT=true` except in
preview mode. The default build remains inexpensive and includes only the small
waveform tutorial plots; cheap outputs never count as completed full executions.

Run the small cache and rendering checks without executing the real tutorials:

```sh
julia --startup-file=no --project=docs docs/test/tutorial_cache.jl
julia --startup-file=no --project=docs docs/test/tutorial_render.jl
```

`docs:dev` watches `docs/src` and active tutorial Julia sources and regenerates Markdown in Documenter's draft mode
before refreshing the browser. The watcher always uses the inexpensive tutorial
mode, regardless of inherited full-execution flags. Julia formats the documentation, but examples and
doctests do not execute; calculated outputs and plots are omitted. Save a source
file and allow generation to finish before expecting the update. Stop with Ctrl+C.
From inside `docs/`, use `npm run docs:dev` instead.

To serve the last generated docs without regeneration, use
`npm --prefix docs run docs:serve`. This watches `docs/build/.documenter` only.
Run the full Julia build above when you need updated example results or docstrings
from package source. `DOCS_MARKDOWN_ONLY=true` skips the website build but still
executes examples unless you also set `DOCS_DRAFT=true`.

## Source organization

Keep explicit overloads in `overloads.jl` beside the structures they extend.
`src/gates/evolution` owns solver-based evolution, and gate calibration/metrics
live in `src/gates/calibration`. Hamiltonians use frequency units; apply `2π` at
direct solver calls using `make_hamiltonian(...; scalar=2pi)`; built-in `evolve` supplies it internally.

## Adding documentation

- Add API docstrings next to their definitions, including units and return values.
- Render each supported API in one reference `@docs` block. Build coverage is strict.
- Put runnable tutorial code in named `@example` blocks. Use assertions for expected behavior and small deterministic models.
- Keep output plots and temporary bundles in the build or temporary directories.
- Add pages to the navigation in `docs/make.jl`.
- Show runnable workflows in copyable Julia code cells with scoped HTML/CSS
  connectors, following the [diagram style](https://github.com/Gavin-Rockwood/QuantumDevices.jl/blob/dev/docs/development/documentation-style/README.md#diagrams).
  Keep execution outputs outside the flow; see the
  [workflow diagrams](../getting_started/workflow.md) for examples.
- Run the production build, package tests for source changes, and `git diff --check`.

CI builds pull requests and deploys the `dev` branch and version tags to
`gh-pages`. Every valid version tag appears in the version picker, including
prereleases. The npm lockfile is committed so site dependencies are reproducible.

## Release workflow

Ongoing work happens on `dev`; `main` records released commits. To publish a
release, merge the validated `dev` work into `main`, set `Project.toml` to the
release version, and run the package tests and docs build. Tag that exact `main`
commit with `v` followed by the project version (for example,
`v0.1.0-alpha.1`), push the tag, and create a GitHub Release. Mark alpha and
beta releases as prereleases. The tag build publishes its own docs, while `dev`
continues to publish at `/dev/`. After release, advance `dev` to the next
development version.

Docs watcher verification marker 20261008.
