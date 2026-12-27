-- 每个应用独立持有运行时状态。动作先于引用它的状态图提交。
local check = require("mdst.check")
local defaults = {
    "component", "event", "attribute", "inventory", "effects", "action", "stategraph", "party", "dialogue",
}
local priority = {
    component = 25, event = 24, attribute = 24, inventory = 24, effects = 24,
    action = 25, stategraph = 26, party = 27, dialogue = 28,
}

return function(app, names)
    if names == nil then names = defaults end
    local kit = {}
    for _, name in ipairs(check.list(names, "gameplay")) do
        assert(priority[name], "unknown gameplay module " .. tostring(name))
        assert(not app.adapters[name] and not kit[name], "duplicate module " .. name)
        kit[name] = require("mdst." .. name).adapter()
    end
    for _, name in ipairs(names) do app:use(name, kit[name], priority[name]) end
    return kit
end
