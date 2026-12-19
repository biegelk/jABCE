using JuMP, HiGHS, Statistics

fname = "./data.toml"
n_iter = 5

# Grid/market parameters
P_ENS = 76
D = [1000, 800, 750, 1100]

# Unit parameters
# Universal parameters
names = ["ngcc", "geothermal"]
cap = [100, 75]    # maximum PL
n_max = [15, 15]   # maximum number of units owned by each agent
c = Dict()
k = Dict()
occ = Dict()

# A1 parameters
c[1] = [25, 75]       # VOM
k[1] = [60, 100]      # FOM, $/kW-yr
occ[1] = [100, 300]   # $/kWe

# A2 parameters
c[2] = [40, 15]       # VOM
k[2] = [90, 30]       # FOM, $/kW-yr
occ[2] = [150, 120]   # $/kWe


# Starting decision variable values
n1 = [4, 5]
n2 = [4, 5]
nt = n1 + n2
lambda = [mean(c) for i in 1:size(D)[1]]
X = [0 for i in size(lambda)[1]]
g = zeros(size(names)[1], size(D)[1])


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


function init_PFopt_model(id, g, lambda)

    m = Model(HiGHS.Optimizer)

    ca = c[id]
    ka = k[id]
    occa = occ[id]

    @variable(m, n[1:2] >= 0)

    @constraint(m, no_shortage, n' * cap >= maximum(D)/(2*2))
    @constraint(m, pf_min[i=1:2], n[i] >= 0)
    @constraint(m, [i=1:2], n[i] <= n_max[i])

    @objective(m, Max, sum(lambda * (n' * g)) - sum(ca .* n .* g) - sum(ka .* cap .* n))

    varset = ["n", "objective"]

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

iterate(n_iter)

