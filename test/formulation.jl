# Tests of the formulations on a 3 bus network. No .sav file is needed.
#
#   bus 1 (ref, gen 1) ---- line 1 ---- bus 2 (PV, gens 2 and 3)
#         \                                /
#       transformer 3                  line 2
#     (tap and shift)                    /
#            \------ bus 3 (PQ) --------/
#                  load 1, shunt 1

using PSSEModels
using PowerModels
using Ipopt
using JuMP
using Test

const solver = JuMP.optimizer_with_attributes(Ipopt.Optimizer, "tol"=>1e-8, "print_level"=>0)

make_bus(i, type, vm) = Dict{String,Any}(
    "index"=>i, "bus_i"=>i, "bus_type"=>type, "vm"=>vm, "va"=>0.0, "vmin"=>0.9, "vmax"=>1.1,
    "base_kv"=>132.0, "area"=>1, "zone"=>1, "owner"=>1)

make_gen(i, bus, pg, qg) = Dict{String,Any}(
    "index"=>i, "gen_bus"=>bus, "pg"=>pg, "qg"=>qg, "gen_status"=>1,
    "pmin"=>0.0, "pmax"=>5.0, "qmin"=>-5.0, "qmax"=>5.0)

make_branch(i, f, t, tap, shift) = Dict{String,Any}(
    "index"=>i, "f_bus"=>f, "t_bus"=>t, "br_status"=>1, "br_r"=>0.01, "br_x"=>0.1,
    "g_fr"=>0.0, "g_to"=>0.0, "b_fr"=>0.02, "b_to"=>0.02, "tap"=>tap, "shift"=>shift,
    "tm_min"=>0.9, "tm_max"=>1.1, "transformer"=>tap != 1.0, "angmin"=>-1.0, "angmax"=>1.0)

function small_network(; tap=0.97, shift=deg2rad(5), bs=0.1, qd=0.3)
    data = Dict{String,Any}(
        "name"=>"small", "baseMVA"=>100.0, "per_unit"=>true,
        "bus"=>Dict{String,Any}("1"=>make_bus(1, 3, 1.02), "2"=>make_bus(2, 2, 1.01), "3"=>make_bus(3, 1, 1.0)),
        "gen"=>Dict{String,Any}("1"=>make_gen(1, 1, 0.5, 0.0), "2"=>make_gen(2, 2, 0.3, 0.1), "3"=>make_gen(3, 2, 0.2, 0.05)),
        "branch"=>Dict{String,Any}("1"=>make_branch(1, 1, 2, 1.0, 0.0), "2"=>make_branch(2, 2, 3, 1.0, 0.0), "3"=>make_branch(3, 1, 3, tap, shift)),
        "load"=>Dict{String,Any}("1"=>Dict{String,Any}("index"=>1, "load_bus"=>3, "pd"=>1.0, "qd"=>qd, "status"=>1)),
        "shunt"=>Dict{String,Any}("1"=>Dict{String,Any}("index"=>1, "shunt_bus"=>3, "gs"=>0.02, "bs"=>bs, "bs_min"=>0.0, "bs_max"=>0.5, "mode"=>1, "status"=>1)),
        "dcline"=>Dict{String,Any}(), "storage"=>Dict{String,Any}(), "switch"=>Dict{String,Any}(),
    )
    set_start_values!(data)
    return data
end

# Power flow with one control variable released and driven to `target`
function solve_with_free_control(model_type, control, i, target)
    return solve_model(small_network(), model_type, solver, pm -> begin
        PSSEModels.build_prob(pm)
        x = var(pm, control, i)
        unfix(x)
        @objective(pm.model, Min, (x - target)^2)
    end)
end

# The same total generation means the same network state: voltages are fixed at buses 1 and 2
function test_same_generation(result, expected)
    gen, gen_expected = result["solution"]["gen"], expected["solution"]["gen"]
    for q in ("pg", "qg")
        @test isapprox(gen["1"][q], gen_expected["1"][q]; atol=1e-5)
        @test isapprox(gen["2"][q] + gen["3"][q], gen_expected["2"][q] + gen_expected["3"][q]; atol=1e-5)
    end
end


@testset "ACP equals the PowerModels power flow" begin
    expected = solve_pf(small_network(), ACPPowerModel, solver)
    result = run_prob(small_network(), ACPPowerModel, solver)
    @test result["termination_status"] == LOCALLY_SOLVED
    test_same_generation(result, expected)
    @test isapprox(result["solution"]["bus"]["3"]["vm"], expected["solution"]["bus"]["3"]["vm"]; atol=1e-6)
    @test isapprox(result["solution"]["bus"]["3"]["va"], expected["solution"]["bus"]["3"]["va"]; atol=1e-6)
end

@testset "ACR equals the PowerModels power flow" begin
    expected = solve_pf(small_network(), ACPPowerModel, solver)
    result = run_prob(small_network(), ACRPowerModel, solver)
    @test result["termination_status"] == LOCALLY_SOLVED
    test_same_generation(result, expected)
end

@testset "PV bus with two generators: only one moves its reactive power" begin
    gen = run_prob(small_network(), ACPPowerModel, solver)["solution"]["gen"]
    @test isapprox(gen["2"]["qg"], 0.1; atol=1e-6) || isapprox(gen["3"]["qg"], 0.05; atol=1e-6)
end

@testset "DCP flow ignores tap and shift" begin
    bus = run_prob(small_network(), DCPPowerModel, solver)["solution"]["bus"]
    expected = solve_pf(small_network(), DCPPowerModel, solver)["solution"]["bus"]
    @test isapprox(bus["2"]["va"], expected["2"]["va"]; atol=1e-6)
    @test isapprox(bus["3"]["va"], expected["3"]["va"]; atol=1e-6)
end

@testset "DCMPP flow uses tap and shift" begin
    solution = run_prob(small_network(), DCMPPowerModel, solver)["solution"]
    va = Dict(i => bus["va"] for (i, bus) in solution["bus"])
    @test isapprox(solution["branch"]["3"]["pf"], (va["1"] - va["3"] - deg2rad(5))/(0.1*0.97); atol=1e-6)
end

@testset "DCPLL has losses in every branch" begin
    result = run_prob(small_network(), DCPLLPowerModel, solver)
    @test result["termination_status"] in (LOCALLY_SOLVED, OPTIMAL)
    for (i, branch) in result["solution"]["branch"]
        @test branch["pf"] + branch["pt"] >= 0.01*branch["pf"]^2 - 1e-6
    end
end

@testset "NFA is solved" begin
    @test run_prob(small_network(), NFAPowerModel, solver)["termination_status"] in (LOCALLY_SOLVED, OPTIMAL)
end

@testset "formulations that are not implemented stop with a message" begin
    @test_throws "does not implement" instantiate_model(small_network(), SOCWRPowerModel, PSSEModels.build_prob)
    @test_throws "does not implement" instantiate_model(small_network(), IVRPowerModel, PSSEModels.build_prob)
end

# Releasing a control and moving it must give the same result as changing it in the data
@testset "free shunt is in the power balance: $T" for T in (ACPPowerModel, ACRPowerModel)
    result = solve_with_free_control(T, :bs, 1, 0.4)
    @test result["termination_status"] == LOCALLY_SOLVED
    test_same_generation(result, solve_pf(small_network(bs=0.4), ACPPowerModel, solver))
end

@testset "free load is in the power balance: $T" for T in (ACPPowerModel, ACRPowerModel)
    result = solve_with_free_control(T, :qd, 1, 0.5)
    @test result["termination_status"] == LOCALLY_SOLVED
    test_same_generation(result, solve_pf(small_network(qd=0.5), ACPPowerModel, solver))
end

@testset "free tap is in the branch flow: $T" for T in (ACPPowerModel, ACRPowerModel)
    result = solve_with_free_control(T, :tm, 3, 1.01)
    @test result["termination_status"] == LOCALLY_SOLVED
    test_same_generation(result, solve_pf(small_network(tap=1.01), ACPPowerModel, solver))
end

@testset "tap range is closed without control" begin
    data = small_network()
    merge!(data["branch"]["3"], Dict("control_mode"=>0, "tm_min"=>112.0, "tm_max"=>145.0))
    set_start_values!(data)
    @test data["branch"]["3"]["tm_min"] == 0.97
    @test data["branch"]["3"]["tm_max"] == 0.97
end

@testset "tap range is kept with voltage control" begin
    data = small_network()
    merge!(data["branch"]["3"], Dict("control_mode"=>1, "tm_min"=>0.9, "tm_max"=>1.1))
    set_start_values!(data)
    @test data["branch"]["3"]["tm_min"] == 0.9
    @test data["branch"]["3"]["tm_max"] == 1.1
end

@testset "multinetwork: each network uses its own data" begin
    data = replicate(small_network(), 2)
    data["nw"]["2"]["branch"]["3"]["shift"] = deg2rad(-5)
    result = run_prob(data, ACPPowerModel, solver; multinetwork=true)
    @test result["termination_status"] == LOCALLY_SOLVED

    va_1 = run_prob(small_network(), ACPPowerModel, solver)["solution"]["bus"]["3"]["va"]
    va_2 = run_prob(small_network(shift=deg2rad(-5)), ACPPowerModel, solver)["solution"]["bus"]["3"]["va"]
    @test isapprox(result["solution"]["nw"]["1"]["bus"]["3"]["va"], va_1; atol=1e-6)
    @test isapprox(result["solution"]["nw"]["2"]["bus"]["3"]["va"], va_2; atol=1e-6)
end

@testset "exported names do not collide with PowerModels" begin
    @test :constraint_power_balance_psse in names(PSSEModels)
    @test !(:constraint_power_balance in names(PSSEModels))
end
