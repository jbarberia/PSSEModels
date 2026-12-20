function variable_load_power(pm::AbstractActivePowerModel; kwargs...)
    variable_load_power_real(pm; kwargs...)
end


function constraint_power_balance_psse(pm::_PM.AbstractActivePowerModel, n::Int, i::Int, bus_arcs, bus_arcs_dc, bus_arcs_sw, bus_gens, bus_storage, bus_loads, bus_shunts)
    p    = get(_PM.var(pm, n),    :p, Dict()); _PM._check_var_keys(p, bus_arcs, "active power", "branch")
    pg   = get(_PM.var(pm, n),   :pg, Dict()); _PM._check_var_keys(pg, bus_gens, "active power", "generator")
    pd   = get(_PM.var(pm, n),   :pd, Dict()); _PM._check_var_keys(pd, bus_loads, "active power", "load")
    ps   = get(_PM.var(pm, n),   :ps, Dict()); _PM._check_var_keys(ps, bus_storage, "active power", "storage")
    psw  = get(_PM.var(pm, n),  :psw, Dict()); _PM._check_var_keys(psw, bus_arcs_sw, "active power", "switch")
    p_dc = get(_PM.var(pm, n), :p_dc, Dict()); _PM._check_var_keys(p_dc, bus_arcs_dc, "active power", "dcline")
    gs   = Dict(k => _PM.ref(pm, n, :shunt, k, "gs") for k in bus_shunts)
    
    cstr = JuMP.@constraint(pm.model,
        sum(p[a] for a in bus_arcs)
        + sum(p_dc[a_dc] for a_dc in bus_arcs_dc)
        + sum(psw[a_sw] for a_sw in bus_arcs_sw)
        ==
        sum(pg[g] for g in bus_gens)
        - sum(ps[s] for s in bus_storage)
        - sum(pd[d] for d in bus_loads)
        - sum(gs[s] for s in bus_shunts)
    )

    if _IM.report_duals(pm)
        _PM.sol(pm, n, :bus, i)[:lam_kcl_r] = cstr        
    end
end


# In the active power models the tap ratio is not a variable of the flow equations: `tm` and
# `bs` have no effect even if they are left free.

"DC flow, same as PowerModels: tap ratio and phase shift are ignored. See `DCMPPowerModel` to include them."
function constraint_ohms_y_oltc_from(pm::AbstractDCPModel, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_fr, b_fr, tap, ta)
    p_fr  = var(pm, n,  :p, f_idx)
    va_fr = var(pm, n, :va, f_bus)
    va_to = var(pm, n, :va, t_bus)

    JuMP.@constraint(pm.model, p_fr == -b*(va_fr - va_to))
end


"DC flow with the tap ratio of the case and the phase shift, using only the branch reactance (`b = -1/br_x`)."
function constraint_ohms_y_oltc_from(pm::AbstractDCMPPModel, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_fr, b_fr, tap, ta)
    p_fr  = var(pm, n,  :p, f_idx)
    va_fr = var(pm, n, :va, f_bus)
    va_to = var(pm, n, :va, t_bus)

    x = -b/(g^2 + b^2)
    JuMP.@constraint(pm.model, p_fr == (va_fr - va_to - ta)/(x*tap))
end


"Nothing to do, the network flow approximation has no voltage angles."
function constraint_ohms_y_oltc_from(pm::AbstractNFAModel, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_fr, b_fr, tap, ta)
end


"Nothing to do, `p_to == -p_fr` in the lossless models."
function constraint_ohms_y_oltc_to(pm::AbstractDCPModel, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_to, b_to, tap, ta)
end


"""
Branch losses, same as PowerModels: `p_fr + p_to >= r*p_fr^2`.

It is a lower bound (convex relaxation). Without an objective that penalizes generation,
the losses can be larger than `r*p_fr^2`.
"""
function constraint_ohms_y_oltc_to(pm::AbstractDCPLLModel, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_to, b_to, tap, ta)
    p_fr = var(pm, n, :p, f_idx)
    p_to = var(pm, n, :p, t_idx)

    r = g/(g^2 + b^2)
    JuMP.@constraint(pm.model, p_fr + p_to >= r*p_fr^2)
end
