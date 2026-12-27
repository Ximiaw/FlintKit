-- 比较两个真实入口产生的声明。成品包测试另行执行注册闭包和游戏回调。
local test = require("tests.test")
local mdst = require("mdst")

local function run(path, env)
    if setfenv then return setfenv(assert(loadfile(path)), env)() end
    return assert(loadfile(path, "t", env))()
end

local function capture(root, file, style)
    local result, calls, total = {}, 0, 0
    local env = {
        TUNING = {}, LOCKS = { NONE = {} }, KEYS = { TIER1 = 1 },
        GLOBAL = {
            EQUIPSLOTS = { BODY = "body" },
            Asset = function(kind, name) return { kind = kind, name = name } end,
        },
        GetModConfigData = function(key)
            if key == "api_style" then return style end
            if key == "yield_count" then return 2 end
            return true
        end,
    }
    env.env = env
    local function new(...)
        local app = mdst.new(...)
        local add, batch = app.add, app.add_many
        function app:add(name, config)
            calls = calls + 1
            return add(self, name, config)
        end
        function app:add_many(name, configs)
            calls = calls + #configs
            return batch(self, name, configs)
        end
        function app:finish()
            require("mdst.audit").check(self)
            result.file = self.file
            for i, item in ipairs(self.queue) do
                result[i] = { name = item.name, config = item.config, priority = item.entry.priority }
                total = total + 1
            end
        end
        return app
    end
    env.require = function(id)
        if id == "mdst" then return { new = new } end
        return require(id)
    end
    run(root .. file .. ".lua", env)
    assert(total > 0 and calls == (style == "chain" and 0 or total), "unexpected API path in " .. root)
    return result
end

local function same(a, b, path)
    assert(type(a) == type(b), path .. " type mismatch")
    if type(a) == "function" then
        local x, y = debug.getinfo(a, "S"), debug.getinfo(b, "S")
        assert(x.source == y.source and x.linedefined == y.linedefined, path .. " different callbacks")
    elseif type(a) == "table" then
        for k, value in pairs(a) do same(value, b[k], path .. "." .. k) end
        for k in pairs(b) do assert(a[k] ~= nil, path .. " extra key " .. k) end
    else
        assert(a == b, path .. " value mismatch")
    end
end

for _, name in ipairs({ "workshop", "training", "expedition", "archive", "relics", "beacon", "automation", "vigil" }) do
    test("dual declaration parity: " .. name, function()
        local root, info = "examples/" .. name .. "/", {}
        run(root .. "modinfo.lua", info)
        local opt = info.configuration_options[#info.configuration_options]
        assert(opt.name == "api_style" and opt.default == "table")
        assert(opt.options[1].data == "table" and opt.options[2].data == "chain")
        local function compare(file)
            same(capture(root, file, "table"), capture(root, file, "chain"), name .. "." .. file)
        end
        compare("modmain")
        if name == "expedition" or name == "vigil" then compare("modworldgenmain") end
    end)
end
