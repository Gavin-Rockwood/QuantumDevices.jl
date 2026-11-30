@testset "Device folder paths and empty-device round trips" begin
    QD = QuantumDevices
    mktempdir() do root
        original = QuantumDevice(:paths; metadata = (; version = 1))
        replacement = QuantumDevice(:paths; metadata = (; version = 2))
        for (label, suffix) in (("plain", ""), ("trailing", "/"), ("dots", "/./"), ("repeated", "///"))
            for overwrite in (false, true)
                destination = joinpath(root, "$(label)_$overwrite")
                input = destination * suffix
                @test save_device(input, original; overwrite) == destination
                @test load_device(input).metadata.version == 1
                bytes = read(joinpath(destination, "device.yaml"))
                @test_throws ArgumentError save_device(input, replacement)
                @test read(joinpath(destination, "device.yaml")) == bytes
                @test save_device(input, replacement; overwrite = true) == destination
                @test load_device(input).metadata.version == 2
            end
        end
        nested = joinpath(root, "new", "parents", "device")
        @test save_device(nested * "/", original) == nested
        @test load_device(nested).name == :paths
        cd(root) do
            destination = joinpath(pwd(), "relative", "device")
            @test save_device("relative//./device/", original) == destination
            @test load_device("relative/device/").name == :paths
        end
        # Unsupported values fail before even creating the missing destination parent.
        bad_parent = joinpath(root, "unsupported")
        bad = QuantumDevice(:bad; metadata = (; unsupported = () -> nothing))
        @test_throws ArgumentError save_device(joinpath(bad_parent, "device"), bad)
        @test !ispath(bad_parent)
        @test isempty(filter(name -> startswith(name, ".quantumdevices-"), readdir(root)))
    end
end

@testset "Generic device save owns only its named child" begin
    mktempdir() do root
        device = QuantumDevice(:named; metadata = (; version = 1))
        cd(root) do
            @test save(device) == joinpath(pwd(), "named")
            @test load_device(joinpath(pwd(), "named")).name == :named
        end
        parent = joinpath(root, "parent")
        mkpath(joinpath(parent, "sibling"))
        write(joinpath(parent, "keep"), "parent")
        write(joinpath(parent, "sibling", "keep"), "sibling")
        destination = joinpath(parent, "named")
        @test save(device; path = parent * "///") == destination
        @test_throws ArgumentError save(device; path = parent)
        updated = QuantumDevice(:named; metadata = (; version = 2))
        @test save(updated; path = parent * "/./", overwrite = true) == destination
        @test load_device(destination).metadata.version == 2
        @test read(joinpath(parent, "keep"), String) == "parent"
        @test read(joinpath(parent, "sibling", "keep"), String) == "sibling"
        @test !ispath(joinpath(destination, "named"))
        for name in ("", ".", "..", "a/b", "a\\b", "/absolute", "C:drive", "null\0name")
            @test_throws ArgumentError save(QuantumDevice(Symbol(name)); path = joinpath(root, "invalid"))
        end
        @test !ispath(joinpath(root, "invalid"))
    end
end

@testset "Destination and staging containment" begin
    QD = QuantumDevices
    mktempdir() do root
        device = QuantumDevice(:safe)
        for destination in (first(splitpath(abspath(root))), pwd(), dirname(pwd()))
            @test_throws ArgumentError save_device(destination * "/", device; overwrite = true)
        end
        file = joinpath(root, "file")
        write(file, "keep")
        @test_throws ArgumentError save_device(file * "/", device; overwrite = true)
        @test read(file, String) == "keep"
        destination = joinpath(root, "destination")
        mkpath(destination)
        link = joinpath(root, "destination-link")
        symlink(destination, link)
        @test_throws ArgumentError save_device(link * "/", device; overwrite = true)
        @test_throws ArgumentError load_device(link * "/")
        dangling = joinpath(root, "dangling")
        symlink(joinpath(root, "missing"), dangling)
        @test_throws ArgumentError save_device(dangling * "/", device)
        # Resolve parent aliases for containment checks, while permitting ordinary
        # symlinked parents and preserving the lexical return path (as with /tmp).
        cwd_parent = joinpath(root, "cwd-parent")
        symlink(dirname(pwd()), cwd_parent)
        @test_throws ArgumentError save_device(joinpath(cwd_parent, basename(pwd())), device; overwrite = true)
        physical_parent = joinpath(root, "physical")
        mkpath(physical_parent)
        alias_parent = joinpath(root, "parent-alias")
        symlink(physical_parent, alias_parent)
        alias_destination = joinpath(alias_parent, "device")
        @test save_device(alias_destination * "/", device) == alias_destination
        @test load_device(alias_destination).name == :safe
        @test isfile(joinpath(physical_parent, "device", "device.yaml"))

        stage = joinpath(root, "stage")
        mkpath(stage)
        for invalid in (stage, joinpath(stage, "child"), root)
            @test_throws ArgumentError QD._commit_bundle!(stage, invalid; overwrite = true)
        end
        nested_stage = joinpath(destination, "stage")
        mkpath(nested_stage)
        @test_throws ArgumentError QD._commit_bundle!(nested_stage, destination; overwrite = true)
        # Lexically different aliases still denote the same physical stage.
        stage_alias = joinpath(alias_parent, "stage")
        mkpath(stage_alias)
        @test_throws ArgumentError QD._commit_bundle!(stage_alias, joinpath(physical_parent, "stage"); overwrite = true)
        elsewhere = joinpath(root, "elsewhere", "device")
        mkpath(dirname(elsewhere))
        @test_throws ArgumentError QD._commit_bundle!(stage, elsewhere)
        @test isdir(stage)
        @test isdir(destination)
    end
end

@testset "Staging lifetime and commit recheck" begin
    QD = QuantumDevices
    mktempdir() do root
        destination = joinpath(root, "missing", "device")
        observed = Ref("")
        write_error = ErrorException("injected write failure")
        caught = try
            QD._with_bundle_stage(destination) do stage
                observed[] = stage
                @test dirname(stage) == dirname(destination)
                @test !ispath(destination)
                write(joinpath(stage, "partial"), "partial")
                throw(write_error)
            end
        catch error
            error
        end
        @test caught === write_error
        @test !ispath(observed[])
        @test !ispath(destination)
        # Failed cleanup reports its recovery path, preserving the primary error.
        cleanup_error(path; recursive) = error("injected cleanup failure")
        @test_logs (:warn, r"Bundle cleanup failed") begin
            caught = try
                QD._with_bundle_stage(destination; cleanup = cleanup_error) do stage
                    observed[] = stage
                    throw(write_error)
                end
            catch error
                error
            end
            @test caught === write_error
        end
        @test isdir(observed[])
        rm(observed[]; recursive = true)
        # A destination created after initial validation is never silently replaced.
        stage = joinpath(dirname(destination), "stage")
        mkpath(stage)
        mkpath(destination)
        write(joinpath(destination, "old"), "old")
        @test_throws ArgumentError QD._commit_bundle!(stage, destination)
        @test read(joinpath(destination, "old"), String) == "old"
        @test isdir(stage)
    end
end

@testset "Replacement rollback and recovery paths" begin
    QD = QuantumDevices
    mktempdir() do root
        function fixture(name)
            parent = joinpath(root, name)
            destination, stage = joinpath(parent, "device"), joinpath(parent, "stage")
            mkpath(destination)
            mkpath(stage)
            write(joinpath(destination, "old"), "original")
            write(joinpath(stage, "new"), "replacement")
            return parent, destination, stage
        end
        for fail_at in (1, 2)
            parent, destination, stage = fixture("failure_$fail_at")
            calls = Ref(0)
            original = ErrorException("injected move failure $fail_at")
            function failing_rename(from, to)
                calls[] += 1
                calls[] == fail_at && throw(original)
                return mv(from, to)
            end
            caught = try
                QD._commit_bundle!(stage, destination; overwrite = true, rename = failing_rename)
            catch error
                error
            end
            @test caught === original
            @test read(joinpath(destination, "old"), String) == "original"
            @test read(joinpath(stage, "new"), String) == "replacement"
            @test sort(readdir(parent)) == ["device", "stage"]
        end
        parent, destination, stage = fixture("rollback_failure")
        calls = Ref(0)
        backup = Ref("")
        original = ErrorException("injected publication failure")
        function failed_rollback(from, to)
            calls[] += 1
            if calls[] == 1
                backup[] = to
                return mv(from, to)
            elseif calls[] == 2
                throw(original)
            end
            error("injected rollback failure")
        end
        caught = try
            QD._commit_bundle!(stage, destination; overwrite = true, rename = failed_rollback)
        catch error
            error
        end
        @test caught isa CompositeException
        @test any(error -> error === original, caught.exceptions)
        @test occursin(backup[], sprint(showerror, caught))
        @test read(joinpath(backup[], "old"), String) == "original"
        @test isdir(stage)
        @test !ispath(destination)
        # Publication succeeded even if removing the retained backup fails.
        parent, destination, stage = fixture("cleanup_failure")
        retained = Ref("")
        function failed_cleanup(path; recursive)
            retained[] = path
            error("injected backup cleanup failure")
        end
        @test_logs (:warn, r"Bundle cleanup failed") begin
            @test QD._commit_bundle!(stage, destination; overwrite = true, cleanup = failed_cleanup) == destination
        end
        @test read(joinpath(destination, "new"), String) == "replacement"
        @test read(joinpath(retained[], "original", "old"), String) == "original"
        @test !ispath(stage)
    end
end
