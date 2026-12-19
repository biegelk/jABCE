module DL

using DataFrames, CSV, TOML

# function load_data()
#     unit_specs = DataFrame(CSV.File(joinpath(@__DIR__, "unit_specs.csv"), header=true, normalizenames=true))
#     agent_data = TOML.parsefile(joinpath(@__DIR__, "agent_data.toml"))
#     return unit_specs, agent_data
# end

function load_data(fname; as_vector=false)
    # Set file handling based on extension
    ext = splitext(fname)[2]

    if (ext == ".csv")
        fdata = DataFrame(CSV.File(joinpath(@__DIR__, fname), header=true, normalizenames=true))
    elseif ext == ".toml"
        fdata = TOML.parsefile(joinpath(@__DIR__, fname))
    end

    if as_vector
        fdata = fdata[!, 1]
    end

    return fdata
end

function adjust_agent_data(base_unit_specs, agent_data)
    agent_unit_specs = deepcopy(base_unit_specs)

    # Iterate over subdictionaries of agent_adj to identify units needing updates
    for (unit_type, unit_data) in agent_data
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
    i = 101    # first type_uid is 101
    for (agent, df) in dict_of_dfs
        df[!, :agent] .= agent
        df.type_uid = i:(i+nrow(df)-1)
        if isempty(all_units)
            all_units = df
        else
            all_units = vcat(all_units, df)
        end

        i += nrow(df)
    end

    return dict_of_dfs, all_units
end


function initialize_unit_pf_data(base_unit_specs, agents_data)
    agents = collect(keys(agents_data))
    agent_unit_specs_dict = Dict()

    for aid in agents
        agent_unit_specs_dict[aid] = adjust_agent_data(base_unit_specs, agents_data[aid])
    end

    agent_unit_specs_dict, all_unit_specs = create_master_unit_type_df(agent_unit_specs_dict)

    return all_unit_specs, agent_unit_specs_dict

end


end