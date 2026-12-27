-- 冒险模块与基础模块可独立选用。地图生成在单独的 Lua 环境注册。
local check = require("mdst.check")
local all = { "equipment", "profession", "quest", "economy", "ai", "dungeon", "ui" }
local priorities = { equipment = 27, profession = 27, quest = 27, economy = 27, ai = 27, dungeon = 28, ui = 29 }

return function(app, names)
    if names == nil then names = all end
    local modules = {}
    for _, name in ipairs(check.list(names, "adventure")) do
        assert(priorities[name], "unknown adventure module " .. tostring(name))
        assert(not modules[name] and not app.adapters[name], "duplicate module " .. name)
        modules[name] = require("mdst." .. name).adapter()
    end
    for _, name in ipairs(names) do app:use(name, modules[name], priorities[name]) end
    return modules
end
