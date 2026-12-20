using PSSE2PowerModels
using PSSEModels
using PowerModels
using Ipopt
using JuMP
using Test

# Run only some groups with: Pkg.test(test_args=["formulation"])
const groups = isempty(ARGS) ? ["formulation", "dc", "ac"] : ARGS

optimizer = JuMP.optimizer_with_attributes(
    Ipopt.Optimizer,
    "tol"=>1e-4,
    "max_iter"=>200,
    "print_level"=>0,
    "nlp_scaling_method"=>"none", # No es necesario en version 64 bits
)

"formulation" in groups && include("formulation.jl")
("dc" in groups || "ac" in groups) && include("powerflow.jl")
