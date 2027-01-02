@testset "Recursive standalone object bundles" begin
    QD = QuantumDevices
    mktempdir() do root
        envelope = EnvelopeSequence(Segment(Constant(; duration = .1); duration = .1),
            Segment(GaussianZero(.02; duration = .1); duration = .1))
        pulse = PulseSequence(Pulse(envelope; amplitude = .2), Pulse(Constant(; duration = .1); amplitude = .3))
        target = Symbolics.variable(:standalone_drive)
        recipe = GateRecipe(:external_model; controls = [Control(:drive, target, pulse)])
        gate = QuantumGate(:standalone, recipe)
        for (name, object) in (("envelope", envelope), ("pulse", pulse), ("pulse_recipe", pulse.recipe), ("recipe", recipe))
            folder = save(object; name, path = root * "/")
            restored = QD.load(folder)
            if object isa GateRecipe
                @test restored isa GateRecipe
                @test restored.model_recipe == object.model_recipe
                @test restored.duration == object.duration
                @test restored.duration_policy == object.duration_policy
                @test restored.terms == object.terms
                @test restored.controls[1].pulse(.05) ≈ object.controls[1].pulse(.05)
            else
                @test typeof(restored) == typeof(object)
            end
            @test_throws ArgumentError load_device(folder)
            manifest = QD.YAML.load_file(joinpath(folder, "device.yaml"))
            @test manifest["schema"] == 7
            @test manifest["format"] == "quantumdevices.bundle"
            @test !isempty(manifest["object_nodes"])
        end
        folder = save(gate; path = root)
        restored = QD.load(folder * "/")
        @test restored isa QuantumGate
        @test restored.recipe.model_recipe == :external_model
        @test restored.name == :standalone
        @test restored.recipe.controls[1].pulse(.05) ≈ pulse(.05)
        manifest = QD.YAML.load_file(joinpath(folder, "device.yaml"))
        @test length(manifest["object_nodes"]) >= 8
        @test any(endswith(file, "pulse_recipe.yaml") for file in values(manifest["object_nodes"]))
        child = first(file for file in values(manifest["object_nodes"]) if endswith(file, "envelope.yaml"))
        @test_throws Exception QD.load(dirname(joinpath(folder, child)))
        @test_throws UndefKeywordError save(pulse; path = root)
        @test parentmodule(QD.load) === QD
        # Diagnostic keys never become storage paths.
        metadata = QuantumDevice(:metadata; metadata = (; nested = Dict("../../odd" => pulse)))
        metadata_folder = save(metadata; path = root)
        @test QD.load(metadata_folder).metadata.nested["../../odd"](.05) ≈ pulse(.05)
        @test all(!startswith(path, "../") for path in keys(QD.YAML.load_file(joinpath(metadata_folder, "device.yaml"))["files"]))
    end
end

@testset "Gate aliases and independent same-name objects" begin
    QD = QuantumDevices
    mktempdir() do root
        device = QuantumDevice(:aliases)
        first_gate = QuantumGate(:same, GateRecipe(:external; duration = 1.))
        second_gate = QuantumGate(:same, GateRecipe(:external; duration = 2.))
        # A complete device needs a valid declared model; a standalone gate need not.
        q = add_component!(device, make_qubit(:q))
        recipe = Recipe(device, [q])
        first_gate.recipe = GateRecipe(recipe; duration = 1.)
        second_gate.recipe = GateRecipe(recipe; duration = 2.)
        add_gate!(device, :first, first_gate)
        add_gate!(device, :alias, first_gate)
        add_gate!(device, :second, second_gate)
        folder = save(device; path = root)
        restored = load_device(folder)
        @test get_gate(restored, :first) === get_gate(restored, :alias)
        @test get_gate(restored, :first) !== get_gate(restored, :second)
        @test get_gate(restored, :first).duration == 1.
        @test get_gate(restored, :second).duration == 2.
        manifest = QD.YAML.load_file(joinpath(folder, "device.yaml"))
        @test length(manifest["gate_nodes"]) == 2
        @test Set(values(manifest["gate_nodes"])) == Set(["gates/alias/gate.yaml","gates/second/gate.yaml"])
        @test length(unique(collect(values(manifest["gate_nodes"])))) == 2
        @test isfile(joinpath(folder,"gates","alias","gate.yaml"))
        @test !isdir(joinpath(folder,"gates","first"))
        @test !isdir(joinpath(folder,"gates","g1"))

        nested = QuantumGate(:unrelated_name,GateRecipe(recipe;duration=3.))
        add_gate!(device,(:CZ,:small_model),nested)
        nested_folder = save(device;path=root,overwrite=true)
        @test isfile(joinpath(nested_folder,"gates","CZ","small_model","gate.yaml"))
        @test !isdir(joinpath(nested_folder,"gates","CZ","small_model","unrelated_name"))
        @test get_gate(load_device(nested_folder),(:CZ,:small_model)).name === :unrelated_name

        # Every occurrence is validated, even when an alias writes no new file.
        add_gate!(device,Symbol("../outside"),first_gate)
        @test_throws ArgumentError save(device;path=root,overwrite=true)
        delete!(device.gates,Symbol("../outside"))
        device.gates[Symbol("../group")] = Dict{Symbol,Union{Dict,QuantumGate}}()
        @test_throws ArgumentError save(device;path=root,overwrite=true)
    end
end

@testset "Authentic schema 5 and explicit schema boundaries" begin
    QD = QuantumDevices
    mktempdir() do root
        device = QuantumDevice(:legacy)
        q = add_component!(device, make_qubit(:q))
        recipe = Recipe(device, [q])
        add_recipe!(device, :model, recipe)
        gate = QuantumGate(:drive, GateRecipe(recipe;
            controls = [Control(:drive, q.variables["ν"], Pulse(Constant(; duration = .1)))]))
        add_gate!(device, gate)
        folder = write_legacy_device_bundle(joinpath(root, "legacy"), device)
        bytes = read(joinpath(folder, "device.yaml"))
        restored = QD.load(folder)
        @test restored.name == :legacy
        @test get_gate(restored, :drive).recipe.controls[1].pulse(.05) == 1
        @test read(joinpath(folder, "device.yaml")) == bytes
        @test QD.RecordWriter().context === nothing
        @test QD._encode_record(gate, QD.RecordWriter(), "gate")["tag"] == "domain"
        current = save(device; path = joinpath(root, "current"))
        manifest = QD.YAML.load_file(joinpath(current, "device.yaml"))
        manifest["format"] = "quantumdevices.device"
        manifest["schema"] = 3
        QD.YAML.write_file(joinpath(current, "device.yaml"), manifest)
        @test_throws ArgumentError QD.load(current)
    end
end

@testset "Source and native prerequisites precede included code" begin
    QD = QuantumDevices
    mktempdir() do root
        function source!(folder, manifest, id, module_name; filename = "source.jl", dependencies = String[])
            relative = "code/$id/$filename"
            file = joinpath(folder, relative)
            mkpath(dirname(file))
            write(file, "module $module_name\nconst included = true\nend\n")
            manifest["files"][relative] = QD._file_digest(file)
            return Dict("id" => id, "module_name" => module_name, "entrypoint" => filename,
                "files" => [filename], "dependencies" => dependencies, "codecs" => [])
        end
        for failure in (:dependency, :module_conflict, :id_conflict, :codec_descriptor, :native_environment, :native_trust, :primitive)
            folder = save(QuantumDevice(Symbol(failure)); path = root, native_checkpoint = true)
            manifest = QD.YAML.load_file(joinpath(folder, "device.yaml"))
            first_module = "QDPreflightFirst_$(failure)"
            first = source!(folder, manifest, "first", first_module)
            manifest["code"] = [first]
            if failure == :dependency
                push!(manifest["code"], source!(folder, manifest, "second", "QDPreflightSecond";
                    dependencies = ["QuantumDevicesDefinitelyMissingDependency"]))
            elseif failure == :module_conflict
                push!(manifest["code"], source!(folder, manifest, "second", first_module; filename = "other.jl"))
            elseif failure == :id_conflict
                push!(manifest["code"], source!(folder, manifest, "first", "QDPreflightOther"; filename = "other.jl"))
            elseif failure == :codec_descriptor
                second = source!(folder, manifest, "second", "QDPreflightMalformedCodec")
                second["codecs"] = [Dict("id" => "missing_version")]
                push!(manifest["code"], second)
            elseif failure == :native_environment
                manifest["producer"]["implementation"] = "incompatible"
            elseif failure == :primitive
                payload = joinpath(folder, manifest["payload"])
                QD.JLD2.jldopen(payload, "w") do file
                    file["bad"] = (; arbitrary = 1)
                end
                manifest["files"][manifest["payload"]] = QD._file_digest(payload)
            end
            QD.YAML.write_file(joinpath(folder, "device.yaml"), manifest)
            report = NamedTuple[]
            @test_throws ArgumentError QD.load(folder; allow_code = true,
                load_native = failure in (:native_environment, :native_trust),
                trusted_native = failure != :native_trust, migration_report = report)
            @test !isdefined(Main, Symbol(first_module))
            @test !haskey(QD._IO_SOURCES, "first")
            @test isempty(report)
        end
    end
end

@testset "Saved object graph rejects corrupt references and kinds" begin
    QD = QuantumDevices
    mktempdir() do root
        for failure in (:unknown, :cycle, :root_kind, :primitive_kind)
            folder = save(QuantumGate(:graph, GateRecipe(:external; duration = 1.)); path = joinpath(root, String(failure)))
            manifest = QD.YAML.load_file(joinpath(folder, "device.yaml"))
            id = manifest["root"]["id"]
            file = manifest["object_nodes"][id]
            node = QD.YAML.load_file(joinpath(folder, file))
            if failure == :unknown
                node["value"] = Dict("tag" => "node_ref", "id" => "absent")
            elseif failure == :cycle
                node["value"] = Dict("tag" => "node_ref", "id" => id)
            elseif failure == :primitive_kind
                node["value"] = Dict("tag" => "number", "type" => "Float64", "value" => "1.0")
            else
                manifest["root_kind"] = "pulse"
            end
            QD.YAML.write_file(joinpath(folder, file), node)
            manifest["files"][file] = QD._file_digest(joinpath(folder, file))
            QD.YAML.write_file(joinpath(folder, "device.yaml"), manifest)
            @test_throws ArgumentError QD.load(folder)
        end
    end
end

@testset "Projection reference metadata roundtrip" begin
    device = QuantumDevice(:projection_metadata_io)
    q = add_component!(device, make_qubit(:q))
    frequency = q.variables["ν"]
    source = Recipe(device, [q])
    recipe = Recipe(source; states=0:1, free=(frequency,), at=(frequency=>5.1,))
    add_recipe!(device, :fixed, recipe)
    add_gate!(device, :fixed_gate, QuantumGate(:fixed_gate, GateRecipe(recipe; duration=1.)))
    mktempdir() do root
        folder = save(device; path=root)
        loaded = load_device(folder)
        restored = loaded.recipes[:fixed]
        @test get_gate(loaded, :fixed_gate).recipe.model_recipe === :fixed
        @test isequal(restored.free, recipe.free)
        @test isequal(restored.at, recipe.at)
        @test QuantumDevices.recipe_equivalent(restored, recipe)
        @test isequal(draft(restored).at, recipe.at)
    end
end
