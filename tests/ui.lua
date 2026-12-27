local test = require("tests.test")
local mdst, install = require("mdst"), require("mdst.adventure")

local function fixture()
    local ui = require("tests.widgets")()
    local app = mdst.new({
        require = ui.require, BODYTEXTFONT = "font",
        AddClassPostConstruct = function(path, fn)
            assert(path == "widgets/controls")
            ui.build = fn
        end,
    })
    local kit = install(app, { "ui" })
    local config = {
        id = "demo", title = "Demo", width = 228,
        rows = { function(p) return p.hp end },
        meter = function(p) return p.hp, 100 end,
        actions = { { id = "cast", label = "Cast", enabled = function(p) return p.ready end,
            click = function(p) p.hp = p.hp + 5 end } },
    }
    return app, kit.ui, config, ui
end

test("ui: defers loading widgets, renders values, gates clicks and cleans up", function()
    local app, kit, c, ui = fixture()
    c.open = false
    app:add("ui", c):finish()
    assert(#ui.widgets == 0 and ui.build)
    local p = { hp = 50, IsValid = function() return true end }
    local controls = ui.controls(p)
    ui.build(controls)
    local panel = kit:find(controls, "demo")
    assert(panel.body.hidden and not panel:press("cast"))
    panel.title.click()
    assert(panel.rows[1].text == "50" and panel.fill.width == 100 and panel.buttons.cast.disabled)
    panel.buttons.cast.click()
    assert(p.hp == 50)
    p.ready = true
    panel.root.draw()
    assert(not panel.buttons.cast.disabled)
    panel.buttons.cast.click()
    assert(p.hp == 55)
    p.hp = 250
    panel:refresh()
    assert(panel.fill.width == 200)
    p.hp = -10
    panel:refresh()
    assert(panel.fill.hidden)
    ui.build(controls)
    assert(kit:find(controls, "demo") == panel)
    local second = ui.controls(p)
    ui.build(second)
    local other = kit:find(second, "demo")
    assert(other ~= panel and not other.open)
    panel:destroy()
    assert(panel.root.killed and panel.root.cancelled and not kit:find(controls, "demo"))
    other.root.remove()
    assert(other.closed and other.root.cancelled and not other:press("cast"))
end)

test("ui: preflight rejects duplicate actions, bad layout and malformed callbacks", function()
    for _, case in ipairs({
        { "duplicate", function(c) c.actions[2] = c.actions[1] end },
        { "columns", function(c) c.columns = .5 end },
        { "row", function(c) c.rows = { "text" } end },
        { "enabled", function(c) c.actions[1].enabled = false end },
    }) do
        local app, _, c, ui = fixture()
        case[2](c)
        test.raises(case[1], function() app:add("ui", c):finish() end)
        assert(not ui.build)
    end
end)

test("adventure: preflight install list, per-application adapters and separate worldgen", function()
    local app = mdst.new({})
    test.raises("unknown adventure", function() install(app, { "ui", "worldgen" }) end)
    test.raises("duplicate module", function() install(app, { "ai", "ai" }) end)
    local first, second = install(app, { "ui", "ai" }), install(mdst.new({}))
    assert(first.ui ~= second.ui and second.dungeon and not first.dungeon)
    test.raises("duplicate module", function() install(app, { "economy", "ai" }) end)
    assert(not app.adapters.economy)
end)
