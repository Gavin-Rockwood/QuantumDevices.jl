@testset "Portable merged gates and replacement calibration history" begin
    device = portable_gate_workflow_fixture()
    check_portable_gate_workflow(device)
    mktempdir() do root
        folder = save(device; path = root)
        restored = load_device(folder)
        @test isequal(restored.parameters, device.parameters)
        @test QuantumDevices.YAML.load_file(joinpath(folder, "device.yaml"))["schema"] == 6
        check_portable_gate_workflow(restored)
    end
end
