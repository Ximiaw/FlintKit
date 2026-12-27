-- 开发工具共用的模块目录。只装配适配器，不执行模组、声明预检或 DST 注册。
local audit = require("mdst.audit")
local Catalog = {}
local topics = {
    resources = "modules", strings = "modules", hooks = "modules", rpc = "modules",
    filters = "recipes", cooking = "modules", placers = "architecture", regimes = "architecture",
    component = "runtime", event = "runtime", attribute = "runtime", inventory = "runtime",
    party = "social", dialogue = "social", action = "interaction", effects = "interaction", stategraph = "interaction",
}

-- 多个模块可能共用一个测试套件。建筑预览和世界规则的说明在架构文档内。
local suites = { placers = "regimes", regimes = "regimes" }

local function keys(t)
    local result = {}
    for key in pairs(t) do result[#result + 1] = key end
    table.sort(result)
    return result
end

local function installation(name, group, priority)
    if group == "builtin" then return nil end
    if group then return ('require("mdst.%s")(app, { "%s" })'):format(group, name) end
    local factory = name == "placers" and "" or ".adapter()"
    return ('app:use("%s", require("mdst.%s")%s, %d)'):format(name, name, factory, priority)
end

function Catalog.read()
    local app, groups = require("mdst").new({}), {}
    for _, name in ipairs({ "resources", "strings", "hooks", "rpc", "prefabs", "character",
        "filters", "recipes", "cooking" }) do
        app:module(name)
        groups[name] = "builtin"
    end
    for _, group in ipairs({ "foundations", "adventure", "gameplay" }) do
        for name in pairs(require("mdst." .. group)(app)) do groups[name] = group end
    end
    app:use("placers", require("mdst.placers"), 42)
    app:use("regimes", require("mdst.regimes").adapter(), 24)
    app:use("worldgen", require("mdst.worldgen").adapter(), 27)

    local names, modules = keys(app.adapters), {}
    assert(#names == 34, "check module coverage")
    for _, name in ipairs(names) do
        local entry = app.adapters[name]
        modules[name] = {
            group = groups[name] or "app:use",
            priority = entry.priority,
            install = installation(name, groups[name], entry.priority),
            fields = keys(assert(audit.fields(entry.adapter))),
            methods = keys(entry.adapter.methods),
            source = "scripts/mdst/" .. name .. ".lua",
            guide = "docs/" .. (topics[name] or name) .. ".md",
            suite = suites[name] or topics[name] or name,
        }
    end
    return names, modules
end

return Catalog
