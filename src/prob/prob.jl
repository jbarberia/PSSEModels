function run_prob(file, model_constructor, optimizer; kwargs...)
    return solve_model(
        file,
        model_constructor,
        optimizer,
        build_prob;
        multinetwork=false,
        ref_extensions=[
            ref_add_area_info!,
            ref_add_zone_info!,
            ref_add_owner_info!,
        ], kwargs...)
end


"""
    build_prob(pm::AbstractPowerModel)

Power flow with the PSS/E variables. Every network of `pm` is built, so it works for both
single and multinetwork data.
"""
function build_prob(pm::AbstractPowerModel)
    for n in nw_ids(pm)
        variable_standard_psse!(pm; nw=n)

        constraint_standard_psse_branch!(pm; nw=n)
        constraint_standard_psse_voltage!(pm; nw=n)
        constraint_standard_psse_bus!(pm; nw=n)
        constraint_standard_psse_dcline!(pm; nw=n)
    end
end


function variable_standard_psse!(pm::AbstractPowerModel; nw::Int=nw_id_default)
    _PM.variable_bus_voltage(pm, nw=nw, bounded=false)
    _PM.variable_gen_power(pm, nw=nw, bounded=false)
    _PM.variable_branch_power(pm, nw=nw, bounded=false)
    _PM.variable_branch_transform_magnitude(pm, nw=nw, bounded=true)
    PSSEModels.variable_load_power(pm, nw=nw, bounded=false)
    PSSEModels.variable_shunt_admittance(pm, nw=nw, bounded=true)
    _PM.variable_dcline_power(pm, nw=nw, bounded=false)
end


function constraint_standard_psse_branch!(pm::AbstractPowerModel; nw::Int=nw_id_default)
    for (i, brn) in ref(pm, nw, :branch)        
        tm = var(pm, nw, :tm, i)
        fix(tm, brn["tap"]; force=true)
    end

    for i in ids(pm, nw, :branch)
        PSSEModels.constraint_ohms_y_oltc_from(pm, i; nw=nw)
        PSSEModels.constraint_ohms_y_oltc_to(pm, i; nw=nw)
    end
end


function constraint_standard_psse_voltage!(pm::AbstractPowerModel; nw::Int=nw_id_default)
    for (i, shunt) in ref(pm, nw, :shunt)
        bs = var(pm, nw, :bs, i)
        fix(bs, shunt["bs"]; force=true)
    end
    
    for (i, load) in ref(pm, nw, :load)
        constraint_fixed_load_power(pm, i; nw=nw)        
    end

    constraint_model_voltage(pm; nw=nw)
end


function constraint_standard_psse_bus!(pm::AbstractPowerModel; nw::Int=nw_id_default)
    for (i,bus) in ref(pm, nw, :ref_buses)
        @assert bus["bus_type"] == 3
        constraint_theta_ref(pm, i; nw=nw)
        constraint_voltage_magnitude_setpoint(pm, i; nw=nw)

        # if multiple generators, fix power generation degeneracies
        if length(ref(pm, nw, :bus_gens, i)) > 1
            for j in collect(ref(pm, nw, :bus_gens, i))[2:end]
                constraint_gen_setpoint_active(pm, j; nw=nw)
                constraint_gen_setpoint_reactive(pm, j; nw=nw)
            end
        end
    end

    for (i,bus) in ref(pm, nw, :bus)
        constraint_power_balance_psse(pm, i; nw=nw)

        # PV Bus Constraints
        if length(ref(pm, nw, :bus_gens, i)) > 0 && !(i in ids(pm, nw, :ref_buses))
            # this assumes inactive generators are filtered out of bus_gens
            @assert bus["bus_type"] == 2

            constraint_voltage_magnitude_setpoint(pm, i; nw=nw)
            for j in ref(pm, nw, :bus_gens, i)
                constraint_gen_setpoint_active(pm, j; nw=nw)
            end

            # only the total reactive power of the bus is determined, so one generator
            # balances it and the others keep the value of the case
            for j in collect(ref(pm, nw, :bus_gens, i))[2:end]
                constraint_gen_setpoint_reactive(pm, j; nw=nw)
            end
        end
    end
end


function constraint_standard_psse_dcline!(pm::AbstractPowerModel; nw::Int=nw_id_default)
    for (i,dcline) in ref(pm, nw, :dcline)
        #constraint_dcline_power_losses(pm, i; nw=nw) not needed, active power flow fully defined by dc line setpoints
        constraint_dcline_setpoint_active(pm, i; nw=nw)

        f_bus = ref(pm, nw, :bus)[dcline["f_bus"]]
        if f_bus["bus_type"] == 1
            constraint_voltage_magnitude_setpoint(pm, f_bus["index"]; nw=nw)
        end

        t_bus = ref(pm, nw, :bus)[dcline["t_bus"]]
        if t_bus["bus_type"] == 1
            constraint_voltage_magnitude_setpoint(pm, t_bus["index"]; nw=nw)
        end
    end
end

