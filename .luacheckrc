std = "lua51"
max_line_length = 120
files["tests/prefabs.lua"] = { self = false }
files["examples/workshop/modmain.lua"] = {
    read_globals = { "env", "TUNING", "GetModConfigData" },
}
files["examples/workshop/modinfo.lua"] = {
    globals = {
        "name", "description", "author", "version", "api_version", "dst_compatible",
        "all_clients_require_mod", "client_only_mod", "configuration_options",
    },
}
files["examples/relics/modmain.lua"] = {
    read_globals = { "env", "GLOBAL", "GetModConfigData" },
}
files["examples/relics/modinfo.lua"] = files["examples/workshop/modinfo.lua"]
files["examples/training/modmain.lua"] = {
    read_globals = { "env", "GLOBAL", "GetModConfigData" },
}
files["examples/training/modinfo.lua"] = files["examples/workshop/modinfo.lua"]
files["examples/expedition/modworldgenmain.lua"] = {
    read_globals = { "env", "LOCKS", "KEYS", "GetModConfigData" },
}
files["examples/expedition/modmain.lua"] = files["examples/training/modmain.lua"]
files["examples/expedition/modinfo.lua"] = files["examples/workshop/modinfo.lua"]
files["examples/archive/modmain.lua"] = files["examples/relics/modmain.lua"]
files["examples/archive/modinfo.lua"] = files["examples/workshop/modinfo.lua"]
files["examples/beacon/modmain.lua"] = files["examples/training/modmain.lua"]
files["examples/beacon/modinfo.lua"] = files["examples/workshop/modinfo.lua"]
files["examples/automation/modmain.lua"] = files["examples/training/modmain.lua"]
files["examples/automation/modinfo.lua"] = {
    globals = {
        "name", "description", "author", "version", "api_version", "dst_compatible", "icon", "icon_atlas",
        "all_clients_require_mod", "client_only_mod", "configuration_options",
    },
}
files["examples/vigil/modinfo.lua"] = files["examples/automation/modinfo.lua"]
files["examples/vigil/modmain.lua"] = files["examples/training/modmain.lua"]
files["examples/vigil/modworldgenmain.lua"] = files["examples/training/modmain.lua"]
