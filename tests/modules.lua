local test = require("tests.test")
local mdst = require("mdst")

test("resources preserve existing assets and deduplicate repeated objects and maps", function()
    local old, new, calls = {}, {}, {}
    local env = {
        Assets = { old },
        AddMinimapAtlas = function(path) calls[#calls + 1] = path end,
        RegisterInventoryItemAtlas = function(atlas, image) calls[#calls + 1] = atlas .. image end,
    }
    local app = mdst.new(env)
    app:add("resources", { assets = { old, new }, minimap = { "map" } })
    app:add("resources", { assets = { new }, minimap = { "map" }, inventory = {
        { atlas = "atlas", image = "icon.tex" },
    } }):prepare()
    assert(#env.Assets == 1 and #calls == 0)
    app:finish()
    assert(#env.Assets == 2 and env.Assets[2] == new)
    assert(table.concat(calls, ",") == "map,atlasicon.tex")
end)

test("strings select a locale and use fallback, preserving siblings", function()
    local env = { STRINGS = { UI = { OTHER = "ok" } } }
    local app = mdst.new(env, { locale = "zh" })
    app:add("strings", { path = { "UI", "PIN" }, text = "Pin", translations = { zh = "别针" } })
    app:add("strings", { path = { "UI", "KEY.X" }, text = "fallback", translations = { en = "X" } })
    app:finish()
    local ui = env.STRINGS.UI
    assert(ui.OTHER == "ok" and ui.PIN == "别针" and ui["KEY.X"] == "fallback")
end)

test("strings reject prefix conflicts before writing", function()
    for _, paths in ipairs({
        { { "A" }, { "A", "B" } },
        { { "A", "B" }, { "A" } },
        { { "A" }, { "A" } },
    }) do
        local env = { STRINGS = {} }
        local app = mdst.new(env)
        for _, path in ipairs(paths) do app:add("strings", { path = path, text = "a" }) end
        test.raises("conflicting STRINGS", function() app:finish() end)
        assert(not next(env.STRINGS))
    end
end)

test("entity hook evaluates side at invocation and forwards all arguments", function()
    local callbacks = {}
    local env = {
        GLOBAL = {},
        AddPlayerPostInit = function(fn) callbacks.player = fn end,
        AddPrefabPostInit = function(name, fn) callbacks[name] = fn end,
        AddComponentPostInit = function(name, fn) callbacks[name] = fn end,
    }
    local echo = function(...) return select("#", ...) end
    mdst.new(env)
        :add("hooks", { kind = "player", side = "master", fn = echo })
        :add("hooks", { kind = "prefab", target = "pine", side = "client", fn = echo })
        :add("hooks", { kind = "component", target = "health", fn = echo })
        :finish()
    env.GLOBAL.TheWorld = { ismastersim = false }
    assert(callbacks.pine({}, nil, false) == 3 and callbacks.player({}) == nil)
    env.GLOBAL.TheWorld = { ismastersim = true }
    assert(callbacks.pine({}) == nil and callbacks.player({}) == 1 and callbacks.health == echo)
    test.raises("side requires", function()
        mdst.new(env):add("hooks", { kind = "component", target = "health", side = "client", fn = echo }):finish()
    end)
end)

test("RPC routes use matching native APIs, preserve nils and check guards", function()
    for _, item in ipairs({ { "server", "" }, { "client", "Client" }, { "shard", "Shard" } }) do
        local target, prefix = item[1], item[2]
        local env, handler = { modname = "workshop-test" }
        env["Add" .. prefix .. "ModRPCHandler"] = function(ns, id, fn)
            assert(ns == env.modname and id == "toggle")
            handler = fn
        end
        env["Get" .. prefix .. "ModRPC"] = function(ns, id) return ns .. "." .. id end
        env["SendModRPCTo" .. (prefix == "" and "Server" or prefix)] = function(id, ...)
            assert(id == "workshop-test.toggle")
            return select("#", ...)
        end
        local app = mdst.new(env):add("rpc", {
            to = target, name = "toggle",
            guard = function(_, flag) return type(flag) == "boolean" end,
            fn = function(_, flag) return flag end,
        })
        test.raises("finish before", function() app:send(target, nil, "toggle") end)
        app:finish()
        assert(handler({}, false) == false and handler({}, 1) == nil)
        assert(app:send(target, nil, "toggle", "recipient", nil, true) == 3)
    end
end)

test("RPC duplicate checks include namespace and destination", function()
    local app = mdst.new({ AddModRPCHandler = function() error("unexpected registration") end })
    local config = { name = "ping", namespace = "test", to = "server", fn = print }
    app:add("rpc", config):add("rpc", config)
    test.raises("duplicate rpc", function() app:finish() end)
end)

test("cooking keeps each cooker independent and preserves ingredient flags", function()
    local calls = {}
    local env = {
        AddIngredientValues = function(names, tags, cooked, dried)
            assert(names[1] == "test_berry" and tags.fruit == 0.5 and not cooked and dried)
            calls[1] = true
        end,
        AddCookerRecipe = function(id, dish)
            assert(calls[1] and dish.name == "test_bowl" and not dish.mutated)
            dish.mutated = true
            calls[id] = dish
        end,
    }
    local dish = { name = "test_bowl", test = function() return true end }
    mdst.new(env)
        :add("cooking", { names = { "test_berry" }, tags = { fruit = 0.5 }, cancook = false, candry = true })
        :add("cooking", { cookers = { "cookpot", "portablecookpot" }, recipe = dish })
        :finish()
    assert(not dish.mutated and calls.cookpot and calls.portablecookpot)
    test.raises("duplicate dish", function()
        mdst.new(env):add("cooking", { recipe = dish }):add("cooking", { recipe = dish }):finish()
    end)
end)

test("cooking supplies a numeric weight to DST without changing recipe templates", function()
    local weights = {}
    local env = { AddCookerRecipe = function(_, dish) weights[dish.name] = dish.weight end }
    local function matches() return true end
    local source = { name = "plain", test = matches }
    mdst.new(env)
        :add("cooking", { recipe = source })
        :add("cooking", { recipe = { name = "light", test = matches, weight = 0.25 } })
        :add("cooking", { recipe = { name = "zero", test = matches, weight = 0 } })
        :finish()
    assert(weights.plain == 1 and weights.light == 0.25 and weights.zero == 0)
    assert(source.weight == nil)

    local bad = mdst.new(env):add("cooking", { recipe = { name = "early", test = matches } })
    bad:add("cooking", { recipe = { name = "bad", test = matches, weight = false } })
    test.raises("recipe.weight", function() bad:finish() end)
    assert(weights.early == nil and weights.bad == nil)
end)

test("preflight catches conflicting adapter text and invalid callable APIs", function()
    local env = { STRINGS = {}, AddRecipeFilter = true }
    local filter = { name = "demo", title = "Work", atlas = "demo.xml", image = "demo.tex" }
    test.raises("AddRecipeFilter must be callable", function()
        mdst.new(env):add("filters", filter):finish()
    end)
    env.AddRecipeFilter = function() error("unexpected registration") end
    local app = mdst.new(env):add("filters", filter)
    app:add("strings", { path = { "UI", "CRAFTING_FILTERS", "DEMO" }, text = "覆写" })
    test.raises("conflicting STRINGS", function() app:finish() end)
    assert(not next(env.STRINGS))
end)
