# Opt-in resolver/import spike; never included by test/runtests.jl.
using Pkg
using TOML

const SQT_REVISION = "403134e6f8fb44eb2bad3eb4ff81280689b856e1"

function dependency_probe(source_path)
    root = normpath(joinpath(@__DIR__, "..", ".."))
    source = abspath(source_path)
    revision = readchomp(`git -C $source rev-parse HEAD`)
    revision == SQT_REVISION || error("Expected SQT revision $SQT_REVISION; got $revision")
    isempty(readchomp(`git -C $source status --porcelain --untracked-files=normal`)) ||
        error("SQT source must be clean")
    baseline = TOML.parsefile(joinpath(root, "Manifest.toml"))["deps"]

    # Keep the directory available for review after the process exits.
    temporary = mktempdir(; cleanup = false)
    environment = joinpath(temporary, "QuantumDevices")
    sqt_source = joinpath(temporary, "SymbolicQuantumTheory")
    mkpath(environment)
    mkpath(sqt_source)
    for name in ("Project.toml", "Manifest.toml", "src")
        cp(joinpath(root, name), joinpath(environment, name))
    end
    for name in ("Project.toml", "src")
        cp(joinpath(source, name), joinpath(sqt_source, name))
    end
    println("Julia: ", VERSION, "\nSQT revision: ", revision, "\nTemporary environment: ", environment)
    ENV["JULIA_PKG_PRECOMPILE_AUTO"] = "0"
    Pkg.activate(environment)
    Pkg.develop(PackageSpec(; path = sqt_source); preserve = Pkg.PRESERVE_ALL)
    Pkg.resolve()

    resolved = TOML.parsefile(joinpath(environment, "Manifest.toml"))["deps"]
    for name in sort!(collect(union(keys(baseline), keys(resolved))))
        before = get(baseline, name, nothing)
        after = get(resolved, name, nothing)
        before == after && continue
        println("Manifest change: ", name, "\n  before: ", before, "\n  after: ", after)
    end
    for name in ("Symbolics", "SymbolicUtils", "TermInterface", "SymbolicQuantumTheory")
        println(name, " version: ", only(resolved[name])["version"])
    end

    # Qualified imports avoid claiming the packages' exported names are disjoint.
    @eval begin
        import QuantumDevices
        import SymbolicQuantumTheory
        collisions = sort!(collect(intersect(
            Set(names(QuantumDevices)), Set(names(SymbolicQuantumTheory)))); by = string)
        println("Shared exported names: ", join(string.(collisions), ", "))
        println("Qualified imports passed")
    end
    return environment
end

length(ARGS) == 1 || error("Usage: julia --startup-file=no test/backend_migration/dependencies.jl /path/to/SymbolicQuantumTheory")
dependency_probe(only(ARGS))
