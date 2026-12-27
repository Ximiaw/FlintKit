local test = require("tests.test")
local catalog = require("tools.catalog")
local mdst = require("mdst")
local audit = require("mdst.audit")
local compile = loadstring or load

test("catalog: each installation snippet enables its module on a fresh app", function()
    local names, entries = catalog.read()
    assert(#names == 34)
    for _, name in ipairs(names) do
        local entry, app = entries[name], mdst.new({})
        if entry.install then
            assert(compile("local app = ...\n" .. entry.install))(app)
        end
        local builder = app:module(name)
        assert(app.adapters[name].priority == entry.priority)
        local fields = audit.fields(app.adapters[name].adapter)
        for _, field in ipairs(entry.fields) do assert(fields[field], field) end
        for _, method in ipairs(entry.methods) do assert(type(builder[method]) == "function", method) end
        assert(app.state == "open" and #app.queue == 0)
        for _, path in ipairs({ entry.source, entry.guide, "tests/" .. entry.suite .. ".lua" }) do
            local file = assert(io.open(path))
            assert(file:read(1))
            file:close()
        end
    end
end)

test("catalog: table fields differ from builder helpers and snapshots are isolated", function()
    local _, entries = catalog.read()
    local recipe = entries.recipes
    assert(table.concat(recipe.methods, " "):find("add_ingredient", 1, true))
    assert(not table.concat(recipe.fields, " "):find("add_ingredient", 1, true))
    recipe.methods[1] = "invalid"
    local _, fresh = catalog.read()
    assert(fresh.recipes.methods[1] ~= "invalid")
end)

test("audit: full paths and suggestions for both APIs before any registration", function()
    for _, chain in ipairs({ false, true }) do
        local calls = 0
        local env = { STRINGS = {}, GetTime = os.clock, modname = "audit",
            AddModRPCHandler = function() calls = calls + 1 end }
        local app = mdst.new(env):add("strings", { path = { "READY" }, text = "ready" })
        local dungeon = require("mdst.adventure")(app, { "dungeon" }).dungeon
        local dialogue = require("mdst.gameplay")(app, { "dialogue" }).dialogue
        local room = { id = "cell", limit = 1, tikk = error }
        local prompt = { label = "Yes", whne = error }
        local node = { text = "Enter?", options = { { label = "No" }, prompt }, txt = "unused" }
        local param = { type = "integer", maax = 2 }
        if chain then
            app:dungeon():new():set_id("crypt"):add_room(room):finish()
            app:dialogue():new():set_id("door"):set_start("ask"):add_node("ask", node):finish()
            app:rpc():new():set_name("open"):set_to("server"):set_fn(error):add_param(param):finish()
        else
            app:add("dungeon", { id = "crypt", rooms = { room } })
            app:add("dialogue", { id = "door", start = "ask", nodes = { ask = node } })
            app:add("rpc", { name = "open", to = "server", fn = error, params = { param } })
        end
        local issues = audit.scan(app)
        assert(#issues == 4 and #audit.scan(app, { nested = false }) == 0)
        assert(issues[1] == "dungeon[2].rooms[1].tikk: unknown field (did you mean tick?)")
        assert(issues[2] == "dialogue[3].nodes.ask.options[2].whne: unknown field (did you mean when?)")
        assert(issues[3] == "dialogue[3].nodes.ask.txt: unknown field (did you mean text?)")
        assert(issues[4] == "rpc[4].params[1].maax: unknown field (did you mean max?)")
        test.raises(table.concat(issues, "\n"), function() audit.check(app):finish() end)
        assert(app.state == "open" and not next(app.context.claimed) and not next(env.STRINGS))
        assert(not next(dungeon.definitions) and not next(dialogue.configs) and calls == 0)
        assert(room.tikk and not room.tick and prompt.whne and node.txt and param.maax == 2)
        room.tick, room.tikk, prompt.when, prompt.whne = room.tikk, nil, prompt.whne, nil
        node.txt, param.max, param.maax = nil, param.maax, nil
        audit.check(app):finish()
        assert(env.STRINGS.READY == "ready" and dungeon.definitions.crypt and dialogue.configs.door and calls == 1)
    end
end)

test("audit: nested rules follow the adapter and skip open data, malformed values and metatables", function()
    local app = mdst.new({})
    local extras = setmetatable({}, { __index = error, __pairs = error })
    app:use("dungeon", { config_fields = "rooms", prepare = error })
    app:add("dungeon", { rooms = { { tikk = extras } } })
    app:use("custom", { config_fields = "rows extras", prepare = error, nested_fields = { rows = "one ore" } })
    app:add("custom", { rows = { false, { owe = true, unrelated = extras }, extras }, extras = extras })
    app:add("rpc", { params = false })
    local issues = audit.scan(app)
    assert(#issues == 2 and issues[1] == "custom[2].rows[2].owe: unknown field")
    assert(issues[2] == "custom[2].rows[2].unrelated: unknown field")
    assert(audit.check(app, { nested = false }) == app)
end)

test("audit: invalid rules fail before inspecting a cyclic application value", function()
    local adapter = { config_fields = "rows", prepare = error }
    adapter.nested_fields = { rows = adapter }
    local data = {}
    data.rows = { data }
    local app = mdst.new({}):use("tree", adapter):add("tree", data)
    test.raises("cycle in nested_fields", function() audit.scan(app) end)
    test.raises("audit nested must be a boolean", function() audit.scan(app, { nested = 0 }) end)
    adapter.nested_fields = { items = "name" }
    test.raises("undeclared collection items", function() audit.scan(app) end)
    adapter.nested_fields = { rows = "rows" }
    assert(audit.check(app) == app and app.state == "open")
end)
