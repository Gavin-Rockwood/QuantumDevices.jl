# Opt-in backend migration spikes

These scripts establish migration evidence without changing the live symbolic
backend. They are not included by `test/runtests.jl`.

Run from the QuantumDevices repository root:

```sh
julia --startup-file=no --project=. test/backend_migration/baseline.jl
julia --startup-file=no --project=../SymbolicQuantumTheory test/backend_migration/contracts.jl
JULIA_PKG_PRECOMPILE_AUTO=0 julia --startup-file=no --compiled-modules=existing test/backend_migration/dependencies.jl ../SymbolicQuantumTheory
```

`baseline.jl` exercises small current-backend physical and ownership contracts;
see [BASELINE.md](BASELINE.md). `contracts.jl` probes the audited SQT public API in
the sibling environment. `dependencies.jl` creates its own temporary environment,
requires a clean SQT checkout at the audited revision, and prints every manifest
entry change and the temporary environment location; see
[DEPENDENCIES.md](DEPENDENCIES.md).

The dependency probe requires the root local Manifest, which is ignored by Git.
A fresh checkout may resolve different versions after instantiation. It performs
no writes to either repository's Project or Manifest; ordinary Julia caches and
registry metadata may be updated. Temporary source paths are probe evidence,
not a production dependency pin. No expensive notebook, optimization or evolution
run is part of these commands.
