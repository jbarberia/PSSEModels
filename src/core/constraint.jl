function constraint_fixed_load_power(pm::_PM.AbstractPowerModel, i::Int; nw::Int=nw_id_default)
    load = ref(pm, nw, :load, i)
    load_pd = load["pd"]
    load_qd = load["qd"]
    
    pd = get(var(pm, nw), :pd, nothing)
    qd = get(var(pm, nw), :qd, nothing)
    
    !isnothing(pd) && fix(pd[i], load_pd; force=true)
    !isnothing(qd) && fix(qd[i], load_qd; force=true)
end


function constraint_gen_reactive_bounds(pm::_PM.AbstractPowerModel, i::Int; nw::Int=nw_id_default)
    if !(haskey(var(pm, nw), :qg))
        return
    end    
    gen = ref(pm, nw, :gen, i)
    qg  = var(pm, nw, :qg, i)
    JuMP.@constraint(pm.model, qg <= gen["qmax"])
    JuMP.@constraint(pm.model, qg >= gen["qmin"])
end
