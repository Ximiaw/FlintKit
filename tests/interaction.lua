local test = require("tests.test")
local entity = require("tests.entity")
local mdst = require("mdst")

local function world()
    local e = {
        TheWorld = { ismastersim = true }, TheNet = { IsDedicated = function() return false end },
        ACTIONS = {}, STRINGS = { ACTIONS = {} }, FRAMES = 1 / 30, handlers = {}, collectors = {},
        require = function(path)
            assert(path == "fx")
            return { { name = "small_puff" } }
        end,
    }
    function e.AddAction(id, label, fn)
        e.ACTIONS[id] = { id = id, fn = fn }
        e.STRINGS.ACTIONS[id] = label
        return e.ACTIONS[id]
    end
    function e.AddComponentAction(kind, component, fn)
        assert(not e.collectors[kind .. component])
        e.collectors[kind .. component] = fn
    end
    function e.ActionHandler(a, state, condition) return { action = a, state = state, condition = condition } end
    function e.AddStategraphActionHandler(g, h) e.handlers[g .. "/" .. h.action.id] = h end
    function e.EventHandler(name, fn) return { name = name, fn = fn } end
    function e.TimeEvent(time, fn) return { time = time, fn = fn } end
    function e.State(spec) return spec end
    function e.AddStategraphState(g, spec) e[g .. "/state"] = spec end
    function e.AddStategraphEvent(g, spec) e[g .. "/event"] = spec end
    function e.SpawnPrefab(prefab)
        local fx = entity.new()
        function fx.entity.SetParent(_, parent) fx.parent = parent end
        function fx.Transform.SetScale(_, x, y, z) assert(x == y and y == z) fx.scale = x end
        function fx.Transform.SetPosition(_, x, y, z) fx.x, fx.y, fx.z = x, y, z end
        function fx:DoTaskInTime(duration, fn) self.duration, self.expire = duration, fn end
        fx.prefab, e.fx = prefab, fx
        return fx
    end
    local app = mdst.new(e)
    local kit = require("mdst.gameplay")(app, { "stategraph", "action", "effects" })
    return app, e, kit
end

local function actors()
    local player, target, item = entity.new(), entity.new(), entity.new()
    player:AddTag("player")
    target:AddTag("fk_beacon")
    target:AddComponent("inspectable")
    target.Transform:SetPosition(0, 0, 4)
    item:AddComponent("inspectable")
    item.components.inventoryitem = {
        owner = player, GetGrandOwner = function(self) return self.owner end,
        IsHeldBy = function(self, owner) return owner == self.owner end,
    }
    return player, target, item
end

local function declare(id, kind, fn)
    return { id = id, kind = kind, label = id, component = "inspectable", perform = fn or entity.noop }
end

test("scene collection merges all actions for one component and respects explicit left clicks", function()
    local app, e, kit = world()
    local player, target = actors()
    app:action():new(declare("talk")):set_right(false):set_invalid_hold_action(true)
        :set_priority(3):set_distance(2):finish()
    local ask = declare("ask")
    ask.invalid_hold_action = false
    app:add_many("action", { ask, declare("rest") })
    app:finish()
    local collect = e.collectors.SCENEinspectable
    local left, right = {}, {}
    collect(target, player, left)
    collect(target, player, right, true)
    assert(#left == 1 and left[1] == kit.action.definitions.talk and left[1].rmb == false)
    assert(left[1].priority == 3 and left[1].distance == 2)
    assert(#right == 2 and right[1] == e.ACTIONS.ASK and right[2] == e.ACTIONS.REST)
    assert(left[1].invalid_hold_action and right[1].invalid_hold_action == false and not right[2].invalid_hold_action)
    assert(e.handlers["wilson/TALK"].state == "doshortaction")
    assert(e.handlers["wilson_client/TALK"].action == left[1])
end)

test("scene server validation rejects stale targets, ghosts and requests from the wrong side", function()
    local app, e = world()
    local player, target = actors()
    local called, allowed = 0, true
    local function perform() called = called + 1 return false, "BUSY" end
    app:action():new(declare("talk", "scene", perform))
        :set_available(function(_, src, t) return src == t and src:HasTag("fk_beacon") end)
        :set_guard(function(act) return allowed and act.doer == player end):finish()
    app:finish()
    local fn, act = e.ACTIONS.TALK.fn, { doer = player, target = target }
    e.TheWorld.ismastersim = false
    local result = {}
    e.collectors.SCENEinspectable(target, player, result, true)
    assert(#result == 1 and not fn(act))
    e.TheWorld = { ismastersim = true }
    allowed = false
    assert(not fn(act))
    allowed = true
    player.tags.playerghost = true
    assert(not fn(act))
    player.tags.playerghost = nil
    target.tags.fk_beacon = nil
    assert(not fn(act))
    target.tags.fk_beacon = true
    target.Transform:SetPosition(4, 0, 1)
    assert(not fn(act) and called == 0)
    target.Transform:SetPosition(4, 0, 0)
    local ok, reason = fn(act)
    assert(not ok and reason == "BUSY" and called == 1)
    target.components.inspectable = nil
    assert(not fn(act))
    target:Remove()
    assert(not fn(act) and not fn({ doer = player }) and called == 1)
end)

test("item collectors normalize arguments and server rechecks ownership, equipment and point range", function()
    local app, e = world()
    local p, target, item = actors()
    local point = { x = 3, z = 0 }
    local act = { doer = p, invobject = item, GetActionPoint = function() return point end }
    local function available(doer, src, t, pos)
        return doer == p and item == src and t == act.target and (pos == nil or pos == point)
    end
    for _, kind in ipairs({ "inventory", "useitem", "equipped", "point" }) do
        app:action():new(declare(kind, kind, function(a) return a == act end)):set_available(available):finish()
    end
    app:finish()
    local entries = {}
    e.collectors.INVENTORYinspectable(item, p, entries)
    e.collectors.POINTinspectable(item, p, point, entries, true, target)
    assert(entries[1] == e.ACTIONS.INVENTORY and entries[1].fn(act))
    assert(entries[2] == e.ACTIONS.POINT and entries[2].fn(act))
    point.x = math.huge
    assert(not entries[2].fn(act))
    point = nil
    assert(not entries[2].fn(act))
    act.target = target
    e.collectors.USEITEMinspectable(item, p, target, entries, true)
    e.collectors.EQUIPPEDinspectable(item, p, target, entries, true)
    assert(entries[3] == e.ACTIONS.USEITEM and entries[3].fn(act))
    assert(entries[4] == e.ACTIONS.EQUIPPED and not entries[4].fn(act))
    item.components.equippable = { IsEquipped = function() return true end }
    assert(entries[4].fn(act))
    target:AddTag("INLIMBO")
    assert(not entries[3].fn(act))
    target.components.inventoryitem = item.components.inventoryitem
    assert(entries[3].fn(act) and not entries[4].fn(act))
    item.components.inventoryitem.owner = target
    for _, a in ipairs(entries) do assert(not a.fn(act)) end
end)

test("action and stategraph preflight rejects duplicate handlers, missing APIs and invalid inputs", function()
    local function fails(message, arrange)
        local app, e = world()
        app:add("action", declare("talk"))
        arrange(app, e)
        test.raises(message, function() app:finish() end)
        assert(not e.ACTIONS.TALK and not next(e.collectors) and not next(e.handlers))
    end
    fails("duplicate action", function(app) app:add("action", declare("talk")) end)
    fails("existing action", function(app, e)
        e.ACTIONS.EAT = {}
        app:add("action", declare("eat"))
    end)
    fails("duplicate stategraph handler", function(app)
        app:add("stategraph", { graph = "wilson", handlers = { { action = "talk", state = "idle" } } })
    end)
    fails("unknown action", function(app)
        app:stategraph():new():set_graph("wilson"):add_handler({ action = "gone", state = "idle" }):finish()
    end)
    fails("action.distance", function(app) app:action():new(declare("far")):set_distance(5) end)
    fails("action.invalid_hold_action", function(app)
        app:action():new(declare("bad")):set_invalid_hold_action(1)
    end)
    fails("action.kind", function(app) app:add("action", declare("bad", "bad")) end)
    fails("AddComponentAction", function(_, e) e.AddComponentAction = nil end)
    fails("conflicting STRINGS", function(app)
        app:add("strings", { path = { "ACTIONS", "TALK" }, text = "说话" })
    end)
end)

test("stategraph maps custom and native actions, state-local and global events, frames and seconds", function()
    local app, e = world()
    local f = entity.noop
    e.ACTIONS.EAT = { id = "EAT" }
    local spec = {
        name = "reading", tags = { "busy" }, server_states = { "reading" },
        onenter = f, onupdate = f, ontimeout = f, onexit = f, forward_server_states = false,
        events = { { name = "AnimOver", fn = f } },
        timeline = { { frame = 3, fn = f }, { time = 1, fn = f } },
    }
    app:stategraph():new():set_graph("book"):add_state(spec):add_event({ name = "Open", fn = f })
        :add_handler({ action = "EAT", state = f, condition = f })
        :add_handler({ action = "read", state = "reading" }):finish()
    app:action():new(declare("read")):set_graphs({}):finish()
    app:prepare()
    assert(not e["book/state"] and not e["book/event"] and not next(e.handlers))
    app:finish()
    local state = e["book/state"]
    assert(state.onenter == f and state.tags[1] == "busy" and state.forward_server_states == false)
    assert(state.events[1].name == "animover" and spec.events[1].name == "AnimOver")
    assert(state.timeline[1].time == .1 and state.timeline[2].time == 1)
    assert(e["book/event"].name == "open" and e.handlers["book/EAT"].condition == f)
    assert(e.handlers["book/READ"].action == e.ACTIONS.READ and not e.handlers["wilson/READ"])
end)

test("stategraph rejects ambiguous names and unsupported timeline definitions before registration", function()
    local f = entity.noop
    local function fails(message, states)
        local app, e = world()
        app:add("action", declare("talk")):add("stategraph", { graph = "book", states = states })
        test.raises(message, function() app:finish() end)
        assert(not e.ACTIONS.TALK and not e["book/state"])
    end
    fails("empty stategraph", {})
    fails("duplicate stategraph state", { { name = "open" }, { name = "open" } })
    fails("duplicate state event", { { name = "a", events = { { name = "A", fn = f }, { name = "a", fn = f } } } })
    fails("duplicate timeline", { { name = "a", timeline = { { time = 1, fn = f }, { frame = 30, fn = f } } } })
    fails("either frame or time", { { name = "a", timeline = { { time = 1, frame = 30, fn = f } } } })
    fails("integer", { { name = "a", timeline = { { frame = .5, fn = f } } } })
end)

test("master effects resolve current world, offset, attachment, lifetime, scale and sound", function()
    local app, e, kit = world()
    local target = entity.new()
    target.Transform.GetWorldPosition = function() return 4, 5, 6 end
    local sound
    target.SoundEmitter = { PlaySound = function(_, name) sound = name end }
    app:effects():new():set_id("ring"):set_prefab("ring_fx"):set_follow(true):set_offset({ 0, 1, 0 })
        :set_duration(3):set_scale(2):set_sound("bell"):set_configure(function(fx, owner, value)
            assert(owner == target and value == "blue")
            fx.colour = value
        end):finish()
    app:add("effects", { id = "puff", prefab = "small_puff" })
    app:finish()
    e.TheWorld.ismastersim = false
    assert(not kit.effects:play("ring", target) and not e.fx)
    e.TheWorld = { ismastersim = true }
    assert(not kit.effects:play("ring", { x = 0, z = 0 }))
    local fx = kit.effects:play("ring", target, "blue")
    assert(not fx.persists and fx.colour == "blue" and fx.scale == 2 and sound == "bell")
    assert(fx.x == 0 and fx.y == 1 and fx.z == 0 and fx.parent == target.entity and fx.duration == 3)
    fx:expire()
    assert(fx.removed)
    local puff = kit.effects:play("puff", target)
    assert(puff.x == 4 and puff.y == 5 and puff.z == 6 and not puff.expire)
    target:Remove()
    assert(not kit.effects:play("puff", target) and not kit.effects:play("unknown", target))
end)

test("local effects skip dedicated servers and validate point coordinates before spawn", function()
    local app, e, kit = world()
    app:add("effects", { id = "hint", prefab = "hint_fx", side = "local" })
    app:finish()
    e.TheNet.IsDedicated = function() return true end
    assert(not kit.effects:play("hint", { x = 3, z = 2 }) and not e.fx)
    e.TheNet.IsDedicated = function() return false end
    assert(not kit.effects:play("hint", { x = math.huge, z = 2 }))
    assert(kit.effects:play("hint", { x = 3, z = 2 }).y == 0)
    e.TheWorld.ismastersim = false
    assert(kit.effects:play("hint", { x = 1, z = 2 }).x == 1)
end)

test("effects reject pooled lifetime overrides, malformed offsets and duplicate IDs", function()
    local function fails(message, extra)
        local app, e, kit = world()
        app:add("effects", { id = "smoke", prefab = "small_puff" }):add("effects", extra)
        test.raises(message, function() app:finish() end)
        assert(not e.fx and not next(kit.effects.definitions))
    end
    fails("duplicate effects", { id = "smoke", prefab = "other" })
    fails("pooled effect", { id = "a", prefab = "small_puff", duration = 2 })
    fails("pooled effect", { id = "a", prefab = "small_puff", side = "local" })
    fails("effects.offset", { id = "a", prefab = "other", offset = { 0, 0 } })
end)

test("beacon preview stays local and only an accepted interaction creates a smoke proxy", function()
    for _, chain in ipairs({ false, true }) do
        local app, e, kit = world()
        local p, station = actors()
        local count = 0
        require("fk_beacon.interaction")(app, kit, chain, function(doer, target)
            assert(doer == p and target == station)
            count = count + 1
            return count > 1
        end)
        app:finish()
        local actions, act = {}, { doer = p, target = station }
        e.TheWorld.ismastersim = false
        e.collectors.SCENEinspectable(station, p, actions, true)
        local talk = actions[1]
        assert(talk == e.ACTIONS.FK_BEACON_TALK and not talk.fn(act) and count == 0)
        assert(e.handlers["wilson_client/FK_BEACON_TALK"].action == talk)
        assert(e.handlers["wilson/FK_BEACON_TALK"].action == talk)
        e.TheWorld.ismastersim = true
        assert(not talk.fn(act) and not e.fx)
        assert(talk.fn(act) and e.fx.prefab == "small_puff" and e.fx.y == 1 and count == 2)
    end
end)

test("interaction guide executes both dust actions and registers native state and event examples", function()
    local file = assert(io.open("docs/interaction.md", "r"))
    local text = file:read("*a")
    file:close()
    local compile = loadstring or load
    local count = 0
    for source in text:gmatch("```lua\r?\n(.-)\r?\n```") do
        count = count + 1
        local _, e = world()
        assert(compile("local env = ...\n" .. source, "@docs/interaction.md"))(e)
        if count <= 2 then
            local p, target = actors()
            target.prefab = "flint"
            assert(e.ACTIONS.GARDEN_WAVE.fn({ doer = p, target = target }) and e.fx.prefab == "small_puff")
        else
            assert(e["wilson/state"].name == "garden_show" and e["wilson/event"].name == "garden_signal")
        end
    end
    assert(count == 3)
end)
