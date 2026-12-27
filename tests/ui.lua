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

test("ui: page changes hide inactive actions and restore the selected page after folding", function()
    local app, kit, c, ui = fixture()
    local player = { hp = 20, ready = true, IsValid = function() return true end }
    local book = {
        id = "journal", title = "Journal", width = 228, icon = "tab_book.tex",
        pages = { c, { id = "info", title = "Info", rows = { function(p) return p.hp end } } },
    }
    app:add("ui", book):finish()
    local controls = ui.controls(player)
    ui.build(controls)
    local panel = kit:find(controls, "journal")
    assert(panel:press("cast") and player.hp == 25)
    ui.labels.Info.click()
    assert(panel.views.demo.root.hidden and panel.rows[1].text == "25" and not panel.fill)
    assert(not panel:press("cast") and not panel:select("missing"))
    panel:toggle()
    player.hp = 90
    panel:toggle()
    assert(panel.current.id == "info" and panel.rows[1].text == "90")
    assert(panel:select("demo") and panel.fill.width == 180)
    panel:destroy()
    assert(not panel:select("info"))
end)

test("ui: preflight catches invalid and conflicting page definitions before registration", function()
    for _, case in ipairs({
        { "1 to 4", {} },
        { "duplicate ui.page", { { id = "demo", title = "X" } } },
        { "duplicate ui.action", { { id = "more", title = "X",
            actions = { { id = "cast", label = "repeat", click = function() end } } } } },
        { "columns", { { id = "bad", title = "X", columns = 0 } } },
    }) do
        local app, _, c, ui = fixture()
        if case[2][1] then table.insert(case[2], 1, c) end
        test.raises(case[1], function()
            app:add("ui", { id = "book", title = "Book", pages = case[2] }):finish()
        end)
        assert(not ui.build)
    end
end)

local function player()
    return { hp = 40, items = {}, ready = true, IsValid = function(p) return not p.invalid end }
end

local function build(ui, app, kit, c, p)
    local controls = ui.controls(p)
    app:add("ui", c):finish()
    ui.build(controls)
    return kit:find(controls, c.id), controls
end

local function menu()
    local app, kit, c, ui = fixture()
    local p = player()
    p.token, p.calls = 1, 0
    p.items = {
        { id = "a", label = "Apple", hint = "Fruit" },
        { id = "b", label = "Berry", enabled = false },
        { id = 3, label = "Carrot" },
    }
    c.list = {
        size = 2, empty = "Empty",
        items = function(owner) return owner.items, owner.token end,
        choose = function(owner, item, index, panel, token)
            assert(owner == p and item == p.items[index] and token == p.token)
            assert(panel:selection() == item.id)
            p.calls = p.calls + 1
        end,
    }
    return ui, app, kit, c, p
end

test("ui: reuses slots, paginates by absolute index and keeps stable selections until data changes", function()
    local ui, app, kit, c, p = menu()
    local panel = build(ui, app, kit, c, p)
    local widgets = #ui.widgets
    local page, total, count = panel:pagination()
    assert(page == 1 and total == 2 and count == 3)
    local first = ui.labels.Apple
    assert(first and ui.labels.Berry.disabled and not panel:choose(2) and not panel:choose(3))
    first.focus()
    assert(panel.view.footer.text == "Fruit")
    first.blur()
    assert(panel.view.footer.text == "")
    assert(not panel:paginate(-1) and not panel:paginate(1.5) and not panel:paginate(3))
    ui.labels["下一页"].click()
    assert(panel:pagination() == 2 and ui.labels.Carrot == first)
    assert(panel.view.next.disabled and panel.view.slots[2].btn.hidden)
    assert(not panel:choose(1) and panel:choose(3) and p.calls == 1)
    assert(not panel.view.slots[1].mark.hidden)
    ui.labels["上一页"].click()
    p.items[3], p.items[2] = p.items[2], p.items[3]
    panel.root.draw()
    local id, index = panel:selection()
    assert(id == 3 and index == 2 and not panel.view.slots[2].mark.hidden)
    panel:paginate(2)
    p.items[3] = nil
    panel:refresh()
    assert(panel:pagination() == 1 and panel.view.nav.hidden and panel.view.tail.y > 0)
    p.items = {}
    panel:refresh()
    assert(not panel:selection() and not panel:choose(1))
    assert(panel.view.empty.text == "Empty" and not panel.view.empty.hidden and first.hidden)
    assert(#ui.widgets == widgets)
end)

test("ui: ignores stale list clicks and confirmation, dispatches each confirmed choice once", function()
    local ui, app, kit, c, p = menu()
    c.list.confirm = function(_, item) return "Pick " .. item.label end
    local panel = build(ui, app, kit, c, p)
    p.items[1].label = "Apricot"
    assert(not panel:choose(1))
    ui.labels.Apricot.click()
    assert(panel.content.hidden and not panel.dialog.hidden and panel.message.text == "Pick Apricot")
    assert(not panel:press("cast") and not panel:choose(1) and not panel:paginate(2))
    ui.labels["取消"].click()
    assert(not panel.pending and not panel:confirm(true) and p.calls == 0)
    assert(panel:choose(1))
    p.token = 2
    assert(not panel:confirm(true) and not panel.pending and p.calls == 0)
    assert(panel:choose(1))
    p.items[1].enabled = false
    assert(not panel:confirm(true) and not panel:choose(1) and p.calls == 0)
    p.items[1].enabled = true
    panel:refresh()
    p.items[1].id = "x"
    assert(not panel:choose(1))
    assert(panel:choose(1))
    ui.labels["确认"].click()
    ui.labels["确认"].click()
    assert(p.calls == 1)
    p.token = 3
    assert(not panel:choose(1) and not panel:selection())
    assert(panel:choose(1))
    panel:toggle()
    assert(not panel:confirm(true) and p.calls == 1)
    panel:destroy()
    assert(not panel:choose(1) and not panel:paginate(1))
end)

test("ui: action prompts recheck dynamic text, conditions, selection and owner", function()
    local ui, app, kit, c, p = menu()
    c.actions[1].confirm = function(owner) return "Spend " .. owner.hp end
    c.actions[1].hint = function(owner) return "Life " .. owner.hp end
    local panel, controls = build(ui, app, kit, c, p)
    ui.labels.Cast.focus()
    assert(panel.view.footer.text == "Life 40")
    p.hp = 42
    panel:refresh()
    assert(panel.view.footer.text == "Life 42")
    assert(panel:press("cast") and panel.message.text == "Spend 42")
    p.hp = 30
    assert(not panel:confirm(true) and p.hp == 30)
    assert(panel:press("cast"))
    p.ready = false
    assert(not panel:confirm(true))
    p.ready = true
    assert(panel:press("cast") and panel:confirm(true) and p.hp == 35)
    assert(panel:press("cast"))
    controls.owner = player()
    assert(not panel:confirm(true) and p.hp == 35)
    panel:refresh()
    assert(panel:press("cast"))
    controls.owner.invalid = true
    assert(not panel:confirm(true) and not panel:choose(1))
end)

test("ui: scoped subscriptions, manual refresh and wake-on-change survive owner changes", function()
    local app, kit, c, ui = fixture()
    local p = player()
    local controls = ui.controls(p)
    app:ui():new(c):set_interval(false):set_open(false):add_event("sync")
        :set_wake(function(owner) return owner.revision end):finish()
    app:finish()
    ui.build(controls)
    local panel = kit:find(controls, c.id)
    assert(not panel.task and not panel.open and panel.root.events.sync.source == p)
    p.revision = 1
    panel.root.events.sync.fn()
    assert(panel.open and panel.rows[1].text == "40")
    panel:toggle()
    p.hp = 99
    panel.root.events.sync.fn()
    assert(not panel.open and panel.rows[1].text == "40")
    p.revision = 2
    panel.root.events.sync.fn()
    assert(panel.open and panel.rows[1].text == "99")
    controls.owner = player()
    panel:refresh()
    assert(panel.root.events.sync.source == controls.owner and panel.rows[1].text == "40")
    panel.root.remove()
    assert(panel.closed and not panel.root.events.sync and not kit:find(controls, c.id))
    ui.build(controls)
    assert(kit:find(controls, c.id) ~= panel)
end)

test("ui: same HUD coordinates same-group launchers across apps and reflows after teardown", function()
    local app, kit, c, ui = fixture()
    local p = player()
    c.scale, c.group, c.anchor = .8, "book", "topright"
    local first, controls = build(ui, app, kit, c, p)
    local b, second_kit, config, w = fixture()
    config.group, config.anchor = "book", "topright"
    b:add("ui", config):finish()
    w.build(controls)
    local second = second_kit:find(controls, config.id)
    assert(first.root.parent == controls.topright_root and first.root.scale == .8 and first.root.x < 0)
    assert(first.title.x == 0 and second.title.x < 0 and not first.open and second.open)
    first:toggle()
    assert(first.open and not second.open)
    first:destroy()
    assert(second.title.x == 0)
    second:destroy()
    assert(not controls._flint_ui_groups)
end)

test("ui: invalid declarations fail before widget installation and invalid item IDs fail at render time", function()
    for _, case in ipairs({
        { "anchor", function(c) c.anchor = "left" end },
        { "scale", function(c) c.scale = 0 end },
        { "interval", function(c) c.interval = true end },
        { "group", function(c) c.group = "" end },
        { "duplicate ui.event", function(c) c.events = { "sync", "sync" } end },
        { "list.size", function(c) c.list.size = 1.1 end },
        { "list.choose", function(c) c.list.choose = nil end },
        { "list.items", function(c) c.list.items = nil end },
        { "list.confirm", function(c) c.list.confirm = false end },
        { "confirm", function(c) c.actions[1].confirm = {} end },
        { "hint", function(c) c.actions[1].hint = 1 end },
        { "wake", function(c) c.wake = true end },
    }) do
        local ui, app, _, c = menu()
        case[2](c)
        test.raises(case[1], function() app:add("ui", c):finish() end)
        assert(not ui.build)
    end
    local ui, app, kit, c, p = menu()
    local panel = build(ui, app, kit, c, p)
    p.items[3].id = "b"
    test.raises("duplicate list item", function() panel:refresh() end)
end)
