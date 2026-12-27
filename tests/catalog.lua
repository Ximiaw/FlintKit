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
