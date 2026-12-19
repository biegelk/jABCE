module UU

using DataFrames, CSV, TOML

function get_data()
    unit_specs = DataFrame(CSV.File(joinpath(@__DIR__, "unit_specs.csv"), header=true, normalizenames=true))
    agent_adj = TOML.parsefile(joinpath(@__DIR__, "agent_data.toml"))
    return unit_specs, agent_adj
end

function adjust_agent_data(id)
    unit_specs, all_agent_adj = get_data()
    agent_adj = all_agent_adj["a$id"]
    agent_unit_specs = deepcopy(unit_specs)

    # Iterate over subdictionaries of agent_adj to identify units needing updates
    for (unit_type, unit_data) in agent_adj
        for (dat, val) in unit_data
            if dat in names(agent_unit_specs)
                agent_unit_specs[agent_unit_specs[!, :unit_name] .== unit_type, dat] *= 1 + val
            end
        end 
    end

    return agent_unit_specs
end


function create_master_unit_type_df(dict_of_dfs)
    all_units = DataFrame()
    i = 1
    for (agent, df) in dict_of_dfs
        df[!, :agent] .= agent
        df.uid = i:(i+nrow(df)-1)
        if isempty(all_units)
            all_units = df
        else
            all_units = vcat(all_units, df)
        end

        i += nrow(df)
    end

    return dict_of_dfs, all_units
end


function main()
    unit_specs, agent_adj = get_data()
    agents = collect(keys(agent_adj))
    agent_unit_specs_dict = Dict()

    for id in 1:length(agents)
        agent_unit_specs_dict[id] = adjust_agent_data(id)
    end

    agent_unit_specs_dict, all_unit_specs = create_master_unit_type_df(agent_unit_specs_dict)

    return all_unit_specs, agent_unit_specs_dict

end

end