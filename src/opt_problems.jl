module OP

using JuMP, HiGHS, Statistics, LinearAlgebra


function load_and_set_up_data(fname)
    # Read in data
    all_data = TOML.parsefile(joinpath(@__DIR__, fname))

    # Set up convenient short names
    unit_specs = all_data["unit_specs"]
    market_data = all_data["market"]
    public_data = all_data["start"]

    # Set up derived sets of starting public data
    public_data["nt"] = n1 + n2
    public_data["lambda"] = fill(mean(c), size(D)[1])
    public_data["X"] = fill(0, size(D)[1])
    public_data["g"] = zeros(size(names)[1], size(D)[1])

    return data
end


function init_dispatch_model(n)

    m = Model(HiGHS.Optimizer)

    @variable(m, g[1:2, 1:4] >= 0)
    @variable(m, X[1:4] >= 0)

    @constraint(m, mkt_equil[t=1:4], sum(n[i] * g[i, t] for i=1:2) + X[t] >= D[t])
    @constraint(m, max_PL[i=1:2, t=1:4], g[i,t] <= cap[i])

    @objective(m, Min, sum((n .* c)' * g) + sum(P_ENS .* X))

    varset = ["g", "X", "lambda", "objective"]

    return m, varset

end


function init_PFopt_model(public_data, agent_id)

    # Concise data references for convenience
    asset_manifest = public_data["asset_manifest"]
    g = public_data["g"]
    lambda = public_data["lambda"]
    unit_specs = public_data["unit_specs"]

    # Start with some convenient data filtering
    # Create a mask selecting the agent's current portfolio
    num_assets = size(asset_manifest)[1]
    a_pf_mask = asset_manifest.agent .== agent_id
    a_pf_comp = ones(length(a_pf_mask)) - a_pf_mask   # Mask complement

    # Create a mask selecting the agent's allowed new unit types
    num_types = size(unit_specs)[1]
    a_us_mask = unit_specs.agent .== agent_id
    a_us_comp = ones(length(a_us_mask)) - a_us_mask

    # Set up the model
    m = Model(HiGHS.Optimizer)

    @variable(m, b[1:num_types] >= 0, Int)  # Nonnegative integer number of new builds by type
    @variable(m, r[1:num_assets], Bin)      # Binary retirement flag for each current asset

    keep = ones(length(r)) - r              # Complement of r
    active_keep = a_pf_mask .* keep         # mask indicating an asset is owned AND not retired by the agent

    # New build box constraint
    @constraint(m, [i=1:num_types], b[i] <= 10)

    # Force decision variable values for non-allowed new build alternatives
    #   to be zero
    @constraint(m, [i=1:num_types], a_us_comp[i] * b[i] <= 0)

    # Force decision variable values for non-active retirement alternatives
    # (other agents, already-retired assets) to be zero
    @constraint(m, [i=1:num_assets], a_pf_comp[i] * r[i] <= 0)

    # Revenue of owned, non-retired assets
    @expression(
        m,
        revenue_curr,
        dot(lambda, g' * active_keep)
    )

    # VOM of owned, non-retired assets
    @expression(
        m,
        VOM_curr,
        sum((asset_manifest[!, :VOM] .* active_keep)' * g)
    )

    # FOM of owned, non-retired assets
    @expression(
        m,
        FOM_curr,
        dot(asset_manifest[!, :FOM], active_keep)
    )

    @objective(
        m,
        Max,
        revenue_curr - VOM_curr - FOM_curr
    )

    varset = ["b", "r", "objective"]

    return m, varset

end



function solve_problem(m, varset)
    println(m)

    optimize!(m)

    is_soln = is_solved_and_feasible(m)
    results = Dict()

    # collect objective value and variable values
    for i = 1:size(varset)[1]
        v = varset[i]
        if !(is_soln)
            val = nothing
        elseif v == "lambda"
            val = dual.(m[:mkt_equil])
        elseif v == "objective"
            val = objective_value(m)
        else
            val = value(m[Symbol(v)])
        end
        results[v] = val
    end

    return results

end


function show_results(all_results)

    for i in 1:size(all_results)[1]
        res = all_results[i]
        key_list = collect(keys(res))

        idx = findfirst(==("iter_num"), key_list)
        if idx !== nothing
            v = popat!(key_list, idx)
            val = res["iter_num"]
            println(string("\n\n\n ", v, " = ", val))
        end

        idx = findfirst(==("objective"), key_list)
        if idx !== nothing
            v = popat!(key_list, idx)
            val = res["objective"]
            println(string(v, " = ", val))
        end

        for j in 1:size(key_list)[1]
            println(string(key_list[j], " = ", res[key_list[j]]))
        end
    end

end


function update_records(all_results, public_data, results, id=nothing)
    push!(all_results, results)

    if (id !== nothing) && (haskey(results, "n"))
        results["n$id"] = results["n"]
    end

    for dat in ["g", "lambda", "X", "n1", "n2"]
        if haskey(results, dat)
            public_data[dat] = results[dat]
        end
    end

    public_data["nt"] = public_data["n1"] + public_data["n2"]

    return all_results, public_data
end


function iterate(n)

    # Set up data structures
    all_results = []
    public_data = Dict(
        "g" => g,
        "lambda" => lambda,
        "X" => X,
        "n1" => n1,
        "n2" => n2,
        "nt" => n1+n2,
    )

    m_dispatch, varset = init_dispatch_model(public_data["nt"])
    results = solve_problem(m_dispatch, varset)
    results["iter_num"] = 0

    all_results, public_data = update_records(all_results, public_data, results)

    for i = 1:n
        for j = 1:2
            println("\n\n\n starting PFopt \n\n\n")
            m, varset = init_PFopt_model(j, public_data["g"], public_data["lambda"])
            results = solve_problem(m, varset)
            results["iter_num"] = i
            all_results, public_data = update_records(all_results, public_data, results, j)
        end

        println("\n\n\n starting dispatch \n\n\n")
        m, varset = init_dispatch_model(public_data["nt"])
        results = solve_problem(m, varset)
        results["iter_num"] = i
        all_results, public_data = update_records(all_results, public_data, results)

   end

    show_results(all_results)    

end


end