# Formulations without an implementation fail here with a clear message, instead of a
# MethodError or an incomplete model.

function _unsupported_formulation(pm)
    error("PSSEModels does not implement $(nameof(typeof(pm))). Supported formulations: " *
          "ACPPowerModel, ACRPowerModel, DCPPowerModel, DCMPPowerModel, DCPLLPowerModel and NFAPowerModel.")
end

for T in (:AbstractPowerModel, :AbstractIVRModel)
    @eval begin
        constraint_ohms_y_oltc_from(pm::$T, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_fr, b_fr, tap, ta) = _unsupported_formulation(pm)
        constraint_ohms_y_oltc_to(pm::$T, n::Int, f_bus, t_bus, f_idx, t_idx, g, b, g_to, b_to, tap, ta) = _unsupported_formulation(pm)
        constraint_power_balance_psse(pm::$T, n::Int, i::Int, bus_arcs, bus_arcs_dc, bus_arcs_sw, bus_gens, bus_storage, bus_loads, bus_shunts) = _unsupported_formulation(pm)
    end
end
