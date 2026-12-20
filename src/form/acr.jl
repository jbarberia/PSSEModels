function constraint_power_balance_psse(pm::_PM.AbstractACRModel, n::Int, i::Int, bus_arcs, bus_arcs_dc, bus_arcs_sw, bus_gens, bus_storage, bus_loads, bus_shunts)
    vr   = var(pm, n, :vr, i)
    vi   = var(pm, n, :vi, i)
    p    = get(_PM.var(pm, n),    :p, Dict()); _PM._check_var_keys(p, bus_arcs, "active power", "branch")
    pg   = get(_PM.var(pm, n),   :pg, Dict()); _PM._check_var_keys(pg, bus_gens, "active power", "generator")
    pd   = get(_PM.var(pm, n),   :pd, Dict()); _PM._check_var_keys(pd, bus_loads, "active power", "load")
    ps   = get(_PM.var(pm, n),   :ps, Dict()); _PM._check_var_keys(ps, bus_storage, "active power", "storage")
    psw  = get(_PM.var(pm, n),  :psw, Dict()); _PM._check_var_keys(psw, bus_arcs_sw, "active power", "switch")
    p_dc = get(_PM.var(pm, n), :p_dc, Dict()); _PM._check_var_keys(p_dc, bus_arcs_dc, "active power", "dcline")
    gs   = Dict(k => _PM.ref(pm, n, :shunt, k, "gs") for k in bus_shunts)

    q    = get(_PM.var(pm, n),    :q, Dict()); _PM._check_var_keys(q, bus_arcs, "reactive power", "branch")
    qg   = get(_PM.var(pm, n),   :qg, Dict()); _PM._check_var_keys(qg, bus_gens, "reactive power", "generator")
    qd   = get(_PM.var(pm, n),   :qd, Dict()); _PM._check_var_keys(qd, bus_loads, "reactive power", "load")
    qs   = get(_PM.var(pm, n),   :qs, Dict()); _PM._check_var_keys(qs, bus_storage, "reactive power", "storage")
    qsw  = get(_PM.var(pm, n),  :qsw, Dict()); _PM._check_var_keys(qsw, bus_arcs_sw, "reactive power", "switch")
    q_dc = get(_PM.var(pm, n), :q_dc, Dict()); _PM._check_var_keys(q_dc, bus_arcs_dc, "reactive power", "dcline")
    bs   = get(_PM.var(pm, n),   :bs, Dict()); _PM._check_var_keys(bs, bus_shunts, "reactive power", "shunt")

    cstr = JuMP.@constraint(pm.model,
        sum(p[a] for a in bus_arcs)
        + sum(p_dc[a_dc] for a_dc in bus_arcs_dc)
        + sum(psw[a_sw] for a_sw in bus_arcs_sw)
        ==
        sum(pg[g] for g in bus_gens)
        - sum(ps[s] for s in bus_storage)
        - sum(pd[d] for d in bus_loads)
        - sum(gs[s] for s in bus_shunts)*(vr^2 + vi^2)
    )

    csti = JuMP.@constraint(pm.model,
        sum(q[a] for a in bus_arcs)
        + sum(q_dc[a_dc] for a_dc in bus_arcs_dc)
        + sum(qsw[a_sw] for a_sw in bus_arcs_sw)
        ==
        sum(qg[g] for g in bus_gens)
        - sum(qs[s] for s in bus_storage)
        - sum(qd[d] for d in bus_loads)
        + sum(bs[s] for s in bus_shunts)*(vr^2 + vi^2)
    )

    if _IM.report_duals(pm)
        _PM.sol(pm, n, :bus, i)[:lam_kcl_r] = cstr
        _PM.sol(pm, n, :bus, i)[:lam_kcl_i] = csti
    end
end


"""
Same model as the ACP version, with `c` and `s` the rectangular form of
`vm_fr*vm_to*cos(va_fr-va_to-ta)` and `vm_fr*vm_to*sin(va_fr-va_to-ta)`.
"""
function constraint_ohms_y_oltc_from(pm::AbstractACRModel, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_fr, b_fr, tap, ta)
    p_fr  = var(pm, n, :p, f_idx)
    q_fr  = var(pm, n, :q, f_idx)
    vr_fr = var(pm, n, :vr, f_bus)
    vr_to = var(pm, n, :vr, t_bus)
    vi_fr = var(pm, n, :vi, f_bus)
    vi_to = var(pm, n, :vi, t_bus)
    tm = var(pm, n, :tm, f_idx[1])

    c = JuMP.@expression(pm.model, cos(ta)*(vr_fr*vr_to + vi_fr*vi_to) + sin(ta)*(vi_fr*vr_to - vr_fr*vi_to))
    s = JuMP.@expression(pm.model, cos(ta)*(vi_fr*vr_to - vr_fr*vi_to) - sin(ta)*(vr_fr*vr_to + vi_fr*vi_to))

    JuMP.@constraint(pm.model, p_fr ==  (g+g_fr)/tm^2*(vr_fr^2 + vi_fr^2) - g/tm*c - b/tm*s)
    JuMP.@constraint(pm.model, q_fr == -(b+b_fr)/tm^2*(vr_fr^2 + vi_fr^2) + b/tm*c - g/tm*s)
end


function constraint_ohms_y_oltc_to(pm::AbstractACRModel, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_to, b_to, tap, ta)
    p_to  = var(pm, n, :p, t_idx)
    q_to  = var(pm, n, :q, t_idx)
    vr_fr = var(pm, n, :vr, f_bus)
    vr_to = var(pm, n, :vr, t_bus)
    vi_fr = var(pm, n, :vi, f_bus)
    vi_to = var(pm, n, :vi, t_bus)
    tm = var(pm, n, :tm, f_idx[1])

    c = JuMP.@expression(pm.model, cos(ta)*(vr_fr*vr_to + vi_fr*vi_to) + sin(ta)*(vi_fr*vr_to - vr_fr*vi_to))
    s = JuMP.@expression(pm.model, cos(ta)*(vi_fr*vr_to - vr_fr*vi_to) - sin(ta)*(vr_fr*vr_to + vi_fr*vi_to))

    JuMP.@constraint(pm.model, p_to ==  (g+g_to)*(vr_to^2 + vi_to^2) - g/tm*c + b/tm*s)
    JuMP.@constraint(pm.model, q_to == -(b+b_to)*(vr_to^2 + vi_to^2) + b/tm*c + g/tm*s)
end
