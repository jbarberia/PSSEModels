# Small network, does not need a .sav file
const PS = PSSEModels
const tight = JuMP.optimizer_with_attributes(Ipopt.Optimizer, "tol"=>1e-8, "print_level"=>0)

function small_case()
    file = joinpath(pkgdir(PowerModels), "test", "data", "matpower", "case5.m")
    data = PowerModels.parse_file(file)
    for (i, bus) in data["bus"]
        bus["owner"] = 1
    end
    branch = data["branch"]["1"]
    branch["tap"], branch["shift"], branch["transformer"] = 0.97, deg2rad(5), true
    bus = first(b["index"] for (i, b) in data["bus"] if b["bus_type"] == 1)
    data["shunt"]["1"] = Dict{String,Any}("index"=>1, "shunt_bus"=>bus, "gs"=>0.02, "bs"=>0.1, "status"=>1)
    set_start_values!(data)
    return data
end

build(data, T, f=PS.build_prob) = instantiate_model(data, T, f)

@testset "formulation" begin
    @testset "ac: $T" for T in (ACPPowerModel, ACRPowerModel)
        data = small_case()
        expected = solve_pf(data, ACPPowerModel, tight)
        result = run_prob(data, T, tight)
        @test expected["termination_status"] == LOCALLY_SOLVED
        @test result["termination_status"] == LOCALLY_SOLVED

        update_data!(data, expected["solution"])
        flows = calc_branch_flow_ac(data)["branch"]
        for (i, branch) in result["solution"]["branch"], k in ("pf", "pt", "qf", "qt")
            @test isapprox(branch[k], flows[i][k]; atol=1e-5)
        end
        # PowerModels leaves the reactive split between generators of a PV bus undetermined
        total(sol, k, bus) = sum(sol["gen"][i][k] for (i, gen) in data["gen"] if gen["gen_bus"] == bus)
        for bus in unique(gen["gen_bus"] for (i, gen) in data["gen"]), k in ("pg", "qg")
            @test isapprox(total(expected["solution"], k, bus), total(result["solution"], k, bus); atol=1e-5)
        end
        for i in unique(gen["gen_bus"] for (j, gen) in data["gen"])
            gens = [j for (j, gen) in data["gen"] if gen["gen_bus"] == i]
            moved = count(j -> !isapprox(result["solution"]["gen"][j]["qg"], data["gen"][j]["qg_start"]; atol=1e-6), gens)
            @test moved <= 1
        end
    end

    @testset "dc: $T" for T in (DCPPowerModel, DCMPPowerModel)
        data = small_case()
        expected = solve_pf(data, T, tight)["solution"]["bus"]
        result = run_prob(data, T, tight)["solution"]["bus"]
        for (i, bus) in expected
            @test isapprox(bus["va"], result[i]["va"]; atol=1e-6)
        end
    end

    @testset "dcmpp uses tap and shift" begin
        va(T) = run_prob(small_case(), T, tight)["solution"]["bus"]
        dcp, dcmpp = va(DCPPowerModel), va(DCMPPowerModel)
        @test maximum(abs(dcp[i]["va"] - dcmpp[i]["va"]) for i in keys(dcp)) > 1e-3
    end

    @testset "dcpll has losses" begin
        data = small_case()
        result = run_prob(data, DCPLLPowerModel, tight)
        @test result["termination_status"] in (LOCALLY_SOLVED, OPTIMAL)
        for (i, branch) in result["solution"]["branch"]
            @test branch["pf"] + branch["pt"] >= data["branch"][i]["br_r"]*branch["pf"]^2 - 1e-6
        end
    end

    @testset "nfa and unsupported formulations" begin
        @test run_prob(small_case(), NFAPowerModel, tight)["termination_status"] in (LOCALLY_SOLVED, OPTIMAL)
        for T in (SOCWRPowerModel, IVRPowerModel)
            @test_throws "does not implement" build(small_case(), T)
        end
    end

    @testset "free controls: $T" for T in (ACPPowerModel, ACRPowerModel)
        # Move one control at a time to the value that reaches a reachable voltage
        for (control, i, value) in ((:bs, 1, 0.4), (:qd, 1, 0.5), (:tm, 1, 1.01))
            key = Dict(:bs=>("shunt", "bs"), :qd=>("load", "qd"), :tm=>("branch", "tap"))[control]
            base = run_prob(small_case(), ACPPowerModel, tight)["solution"]
            moved_data = small_case()
            moved_data[key[1]]["$i"][key[2]] = value
            set_start_values!(moved_data)
            moved = run_prob(moved_data, T, tight)["solution"]

            data = small_case()
            result = solve_model(data, T, tight, pm -> begin
                PS.build_prob(pm)
                x = var(pm, control, i)
                unfix(x)
                @objective(pm.model, Min, (x - value)^2)
            end)
            @test result["termination_status"] == LOCALLY_SOLVED
            for (j, gen) in result["solution"]["gen"]
                @test isapprox(gen["qg"], moved["gen"][j]["qg"]; atol=1e-4)
            end
            @test any(abs(gen["qg"] - base["gen"][j]["qg"]) > 1e-3 for (j, gen) in moved["gen"])
        end
    end

    @testset "control ranges" begin
        data = small_case()
        branch = data["branch"]["1"]
        for (mode, closed) in ((0, true), (1, false), (-1, false), (2, false), (3, false))
            branch["control_mode"], branch["tm_min"], branch["tm_max"] = mode, 0.9, 1.1
            set_start_values!(data)
            @test (branch["tm_min"] == branch["tm_max"] == branch["tap"]) == closed
        end
    end

    @testset "multinetwork" begin
        data = small_case()
        single = run_prob(data, ACPPowerModel, tight)["solution"]
        mn = replicate(data, 2)
        # the second network must use its own data
        mn["nw"]["2"]["branch"]["1"]["shift"] = deg2rad(-5)
        other = small_case()
        other["branch"]["1"]["shift"] = deg2rad(-5)
        other = run_prob(other, ACPPowerModel, tight)["solution"]

        result = run_prob(mn, ACPPowerModel, tight; multinetwork=true)
        @test result["termination_status"] == LOCALLY_SOLVED
        for (n, expected) in (("1", single), ("2", other)), (i, bus) in expected["bus"]
            @test isapprox(bus["va"], result["solution"]["nw"][n]["bus"][i]["va"]; atol=1e-5)
        end

        pm = build(replicate(small_case(), 2), ACPPowerModel)
        before = num_constraints(pm.model; count_variable_in_set_constraints=false)
        PS.constraint_gen_reactive_bounds(pm, 1; nw=2)
        @test num_constraints(pm.model; count_variable_in_set_constraints=false) == before + 2
    end

    @testset "exports" begin
        for f in (:variable_standard_psse!, :constraint_standard_psse_bus!, :constraint_power_balance_psse)
            @test Base.isexported(PSSEModels, f)
        end
        # an exported name shared with PowerModels would be ambiguous for the user
        shared = filter(n -> Base.isexported(PowerModels, n) && getfield(PSSEModels, n) !== getfield(PowerModels, n), names(PSSEModels))
        @test isempty(shared)
    end
end
