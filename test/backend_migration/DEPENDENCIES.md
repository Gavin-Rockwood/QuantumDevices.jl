# Dependency spike

The isolated resolver and qualified import probe passed on Julia **1.13.2** using
the clean sibling `../SymbolicQuantumTheory` at commit
`403134e6f8fb44eb2bad3eb4ff81280689b856e1`. Its configured origin is
`https://github.com/Gavin-Rockwood/SymbolicQuantumTheory.git`.

The script copies QuantumDevices' Project, Manifest and source, and the clean
SQT Project and source into a temporary directory. It develops only that copied
SQT source with `PRESERVE_ALL`, resolves, compares complete manifest entries and
imports both packages with qualified names. It retains the temporary environment
for inspection. The source repositories' Project and Manifest files are untouched.
Normal Julia caches, registry metadata and package usage logs may be updated.

Measured manifest changes:

| Entry | Change |
| --- | --- |
| SymbolicQuantumTheory | Added v0.1.0 with a temporary source path |
| QuantumDevices | Added SymbolicQuantumTheory to its dependency list |
| Existing package versions | No changes |
| Symbolics | Remains 7.46.0 |
| SymbolicUtils | Remains 4.51.0 |
| TermInterface | Remains 2.0.1; already present transitively |

Both qualified imports passed. The intersection of public exported names from
`names(QuantumDevices)` and `names(SymbolicQuantumTheory)` was empty. This checks
the current module exports; it is not a guarantee about future exports or method
interactions. No package tests, model construction, optimization or evolution ran.

This is local revision evidence, not registered-release support. For eventual
dependency integration, verify the repository URL and use an immutable revision,
for example `Pkg.add(PackageSpec(url = verified_url,
rev = "403134e6f8fb44eb2bad3eb4ff81280689b856e1"))`, then retain the resulting
Manifest. The temporary `develop` path is deliberately unsuitable for committing
as the production pin. The upstream Project declares Julia `1.10`; this probe only
establishes execution on 1.13.2, not the repository's full Julia support matrix.

The root Manifest is ignored by Git. This exact-version result depends on the
existing local Manifest; instantiating a fresh checkout may resolve differently.
The first sandboxed run failed writing Julia's package usage log; the rerun with
normal Julia cache access passed. The run log was `/tmp/qd-sqt-dependencies.log`.
