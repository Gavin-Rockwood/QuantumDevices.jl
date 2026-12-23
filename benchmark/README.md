# Performance measurements

## Warmed pulse allocations

Measure repeated public pulse evaluations and compiled waveform callbacks after
warming each callback.

```sh
julia --startup-file=no --project=. benchmark/pulse_allocations.jl
```

The script reports allocated bytes for 10,000 evaluations of a scalar pulse, a
flat sequence, a nested sequence, and a heterogeneous nested sequence with a
carrier. Samples lie inside an active child. The carrier case uses `t = .81`
after an outer delay of `.3`. Preallocated inputs and output storage keep setup
and printing outside the measurement. Every result is stored and the printed
checksum makes the evaluated values observable.

The first four rows measure public `pulse(t)` calls. Rows ending in `compiled`
measure the internal waveform callback created by
`QuantumDevices._compile_waveform(pulse.recipe)` and called with
`waveform(nothing, t, t)`. Callback construction happens before measurement.
Both groups use the same warmed sample loop and output storage. Compare them
separately to distinguish public call overhead from waveform evaluation. The
compiled rows depend on an internal API and may need updating when it changes.

Compare at least three fresh processes per revision on the same Julia version,
environment and machine, after precompilation, with no concurrent Julia jobs.
Compare median total bytes for each case and check that the checksums agree.
Use these measurements to identify changes in callback allocations.

## Device loading latency

Measure package import, the first device load in a fresh process, and a repeated
load separately. Run from the repository root, using a new destination folder:

```sh
julia --startup-file=no --project=. benchmark/load_device.jl create /tmp/qd-load-benchmark 1
julia --startup-file=no --project=. benchmark/load_device.jl measure /tmp/qd-load-benchmark 1
```

Creation runs separately so saving cannot warm the measured loader. The fixture
contains a transmon declaration, a model recipe, a pulse gate, and a primitive
array payload. Neither command builds a model, evolves a state, or optimizes.
The `measure` command also accepts an existing device bundle with default portable
loading options. It reads the folder without changing it.

The report includes elapsed time, compilation time, recompilation time, and
allocated bytes. `@timed @eval` includes compilation needed by the first call.
Compare fresh processes on the same Julia version and environment, after package
precompilation has finished; avoid concurrent Julia jobs. These measurements are
diagnostics rather than unit-test thresholds.

The package precompiles a small builtin save/load workflow to reduce first-load
compilation. This increases package precompilation work and cache size. It covers
portable transmon, recipe, GaussianZero pulse, gate, and primitive array loading;
other pulse types, numerical artifacts, custom codecs, and trusted native
checkpoints can still compile additional methods on first use. There is no model
build, evolution, or optimization in the workload.

To inspect scaling, create independent fixtures with 1, 10, and 50 components:

```sh
for count in 1 10 50; do
    julia --startup-file=no --project=. benchmark/load_device.jl create "/tmp/qd-load-scale-$count" "$count"
    julia --startup-file=no --project=. benchmark/load_device.jl measure "/tmp/qd-load-scale-$count" "$count"
done
```

Each component has its own named transmon, recipe, and gate. Distinct component
identities prevent recipe content interning from reducing the fixture to one
physical recipe. The optional count on `measure` checks the restored registries
and names after timing, and the report includes saved bundle bytes. Each load is
cold within its own process; the package cache remains reusable across processes.
This isolates growth with object count for these fixed declaration shapes.
Deeper recipe trees, larger captured state selections, and different artifact
shapes can trigger additional specialization beyond this benchmark.

To expose compilation associated with a wider captured recipe, append `combined`
to both commands. For example:

```sh
julia --startup-file=no --project=. benchmark/load_device.jl create /tmp/qd-load-combined-10 10 combined
julia --startup-file=no --project=. benchmark/load_device.jl measure /tmp/qd-load-combined-10 10 combined
```

This adds one recipe containing all components to the independent recipes and
gates. Snapshot collection lengths and input aliases are runtime data, so wider
recipes reuse the same storage types. This stress check measures any remaining
compilation and loading growth beyond the small precompile workload. It records
only declarations and retained-state requests, without allocating a joint
Hilbert-space matrix. The report includes manifest recipe-node count, total file
count, and total saved bytes so interning and I/O growth remain visible. Run the
same shape with counts 1, 10, and 50 in separate processes.
