using DataFrames, CSV, TOML
includet("./data_load.jl")
includet("./opt_problems.jl")

function initialize_asset_manifest(base_unit_specs, agent_pfs)
    am = DataFrame()
    asset_uid = 1001   # first asset uid is 1001

    for agent in keys(agent_pfs)
        for unit_type in keys(agent_pfs[agent])
            type_data = filter(
                row -> row.agent == agent && row.unit_name == unit_type,
                base_unit_specs,
            )
            for i in 1:agent_pfs[agent][unit_type]
                type_data[!, :asset_uid] .= asset_uid
                append!(am, type_data; cols=:union)
                asset_uid += 1
            end
        end
    end

    return am

end


function initialize_public_data(all_us, asset_manifest, demand)
    public_data = Dict(
        "D" => demand,
        "lambda" => zeros(size(demand)[1]),
        "X" => zeros(size(demand)[1]),
        "asset_manifest" => asset_manifest,
        "g" => zeros(size(asset_manifest)[1], size(demand)[1]),
        "unit_specs" => all_us,
    )

    return public_data

end


function main()
    base_unit_specs = DL.load_data("unit_specs.csv")
    agents_data = DL.load_data("agent_data.toml")
    demand = DL.load_data("demand.csv"; as_vector=true)
    system_data = DL.load_data("system_data.toml")
    agent_pfs = DL.load_data("agent_starting_pfs.toml")

    us_all, agent_us_dict = DL.initialize_unit_pf_data(base_unit_specs, agents_data)
    asset_manifest = initialize_asset_manifest(us_all, agent_pfs)
    public_data = initialize_public_data(us_all, asset_manifest, demand)

    for agent in keys(agent_us_dict)
        m, varset = OP.init_PFopt_model(public_data, agent)
        results = OP.solve_problem(m, varset)
    end
end