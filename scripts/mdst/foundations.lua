-- Install only the adapters named by the caller. Applications own their registries.
local check = require("mdst.check")
local priorities = { persistence = 21, network = 22, combat = 23, buff = 24, skill = 25, boss = 26 }
local all = { "persistence", "network", "combat", "buff", "skill", "boss" }

return function(app, names)
    if names == nil then names = all end
    local modules = {}
    for _, name in ipairs(check.list(names, "foundations")) do
        assert(priorities[name], "unknown foundation " .. tostring(name))
        assert(not modules[name], "duplicate foundation " .. name)
        assert(not app.adapters[name], "duplicate module " .. name)
        modules[name] = require("mdst." .. name).adapter()
    end
    for _, name in ipairs(names) do app:use(name, modules[name], priorities[name]) end
    return modules
end
