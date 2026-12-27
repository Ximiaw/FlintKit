local test = require("tests.test")
local entity = require("tests.entity")
local mdst = require("mdst")

local function setup(client)
    local env = { TheWorld = { ismastersim = not client }, hooks = {}, replicas = {} }
    function env.AddPrefabPostInit(name, fn) env.hooks[name] = fn end
    function env.AddReplicableComponent(name) env.replicas[name] = true end
    local app = mdst.new(env)
    local kit = require("mdst.gameplay")(app, { "component", "attribute", "event", "inventory" })
    return app, kit, env
end

local function actor()
    local inst, tasks = entity.new(), {}
    inst.listeners = {}
    function inst.ListenForEvent(owner, name, fn, source)
        local t = (source or owner).listeners
        t[name] = t[name] or {}
        t[name][fn] = true
    end
    function inst.RemoveEventCallback(owner, name, fn, source)
        local t = (source or owner).listeners
        if t[name] then t[name][fn] = nil end
    end
    function inst.PushEvent(source, name, data)
        local queue = {}
        for fn in pairs(source.listeners[name] or {}) do queue[#queue + 1] = fn end
        for _, fn in ipairs(queue) do fn(source, data) end
    end
    function inst.DoPeriodicTask(_, interval, fn, delay)
        local task = { interval = interval, delay = delay, fn = fn }
        function task.Cancel(t) t.closed = true end
        tasks[#tasks + 1] = task
        return task
    end
    function inst.DoTaskInTime(owner, delay, fn) return owner:DoPeriodicTask(nil, fn, delay) end
    function inst.RemoveComponent(owner, name)
        local comp = owner.components[name]
        owner.components[name] = nil
        if comp.OnRemoveFromEntity then comp:OnRemoveFromEntity() end
    end
    return inst, tasks
end

test("runtime failures leave hooks, replicas and definitions untouched", function()
    local cases = {
        { "component", { id = "x", prefabs = { "abc", "abc" } }, "duplicate component prefab" },
        { "attribute", { id = "x", base = 0, min = 1, max = 0 }, "attribute.max" },
        { "event", { id = "x", timers = { { interval = 0, fn = entity.noop } } }, "positive" },
        { "event", { id = "x", listeners = { { event = "tick", once = 1, fn = entity.noop } } }, "once" },
        { "inventory", { id = "x", costs = { gold = 0.5 } }, "amount" },
        { "inventory", { id = "x", rewards = { gold = 257 } }, "too many rewards" },
        { "inventory", { id = "x", rewards = { gold = 1 } }, "SpawnPrefab" },
        { "component", { id = "ledger" }, "duplicate component" },
    }
    for _, case in ipairs(cases) do
        local app, kit, env = setup()
        app:add("component", { id = "ledger", replica = true, prefabs = { "fire" } })
        app:add("attribute", { id = "power", base = 0 })
        app:add(case[1], case[2])
        test.raises(case[3], function() app:finish() end)
        assert(not next(env.hooks) and not next(env.replicas) and not next(kit.attribute.definitions))
    end
end)

test("component keeps native methods and borrows existing instances", function()
    local app, kit, env = setup()
    local api, owner = kit.component, actor()
    local class = require("mdst.component").class(function(self) self.count = 0 end)
    function class:OnRemoveFromEntity() self.removed = true end
    local function init(comp) comp.count = comp.count + 1 end
    local function cleanup(comp, _, why) comp.cleanup = why end
    function owner.AddComponent(inst, name) inst.components[name] = class(inst) end
    app:component():new():set_id("ledger"):set_replica(true):set_init(init)
        :set_cleanup(cleanup):add_prefab("fire"):finish()
    app:finish()
    assert(env.replicas.ledger)
    env.hooks.fire(owner)
    local c = api:attach(owner, "ledger")
    assert(c.count == 1 and c.inst == owner)
    owner:RemoveComponent("ledger")
    assert(c.cleanup == "component" and c.removed and not api:find(owner, "ledger"))
    local second = api:attach(owner, "ledger")
    assert(api:detach(owner, "ledger") and not api:detach(owner, "ledger"))
    assert(second.cleanup == "detach" and second.removed and not owner.components.ledger)
    owner:AddComponent("ledger")
    local third = api:attach(owner, "ledger")
    assert(api:detach(owner, "ledger") and owner.components.ledger == third)
    assert(not third.removed and third.OnRemoveFromEntity == class.OnRemoveFromEntity)
    assert(api:attach(owner, "ledger") == third)
    owner:Remove()
    assert(third.cleanup == "entity" and not api:find(owner, "ledger"))
end)

test("component init error unwinds owned component", function()
    local app, kit = setup()
    app:add("component", { id = "ledger", init = function() error("init fail") end })
    app:finish()
    local inst = actor()
    test.raises("init fail", function() kit.component:attach(inst, "ledger") end)
    assert(not inst.components.ledger and not kit.component:find(inst, "ledger"))
end)

test("client can read replica and listen locally, never change server state", function()
    local app, kit, env = setup(true)
    app:add("component", { id = "ledger", replica = true, prefabs = { "fire" } })
    app:add("attribute", { id = "power", base = 1 })
    app:add("event", { id = "server" }):add("event", { id = "hud", side = "client" })
    app:add("inventory", { id = "pay", costs = { twigs = 1 } })
    app:finish()
    local inst = actor()
    env.hooks.fire(inst)
    assert(not kit.component:attach(inst, "ledger") and not inst.components.ledger)
    assert(not kit.component:replica(inst, "ledger"))
    inst.replica = { ledger = {} }
    assert(kit.component:replica(inst, "ledger") == inst.replica.ledger)
    assert(not kit.attribute:attach(inst, "power"))
    assert(not kit.event:attach(inst, "server") and kit.event:attach(inst, "hud"))
    assert(not kit.inventory:exchange(inst, "pay") and not kit.inventory:count(inst, "twigs"))
end)

test("attribute updates are clamped, reversible, isolated and serializable", function()
    local app, kit = setup()
    local changes = 0
    local function changed(_, new, old, value)
        changes = changes + 1
        assert(new ~= old and value:get() == new and not value:clear())
    end
    app:attribute():new():set_id("power"):set_base(10):set_min(0):set_max(20):set_on_change(changed):finish()
    app:finish()
    local inst = actor()
    local val = kit.attribute:attach(inst, "power")
    assert(val == kit.attribute:attach(inst, "power"))
    assert(val:set("a", { add = 2, mult = 1.5 }) and val:get() == 18)
    assert(val:set("b", { add = 4 }) and val:get() == 20)
    assert(val:set("b", { add = 2 }) and changes == 2)
    local save = val:save()
    assert(val:set("a", { mult = 0 }) and val:get() == 0)
    assert(val:remove("a") and val:get() == 12)
    assert(val:set_base(-5) and val:get() == 0)
    assert(val:load(save) and val:get() == 20)
    save.mods.a.mult = math.huge
    test.raises("finite", function() val:load(save) end)
    test.raises("finite", function() val:set("overflow", { mult = 1e308 }) end)
    assert(val:remove("b") and val:get() == 18 and val:clear() and val:get() == 10)
    inst:Remove()
    assert(not kit.attribute:find(inst, "power") and not val:clear())
end)

test("event external listeners, guarded once, recursion and source cleanup", function()
    local app, kit = setup()
    local owner, source, calls = actor(), actor(), 0
    app:event():new():set_id("ping"):set_side("both"):add_listener({
        event = "hit", source = function() return source end, once = true,
        guard = function(_, n) return n > 0 end,
        fn = function(inst, n, from)
            assert(inst == owner and from == source)
            calls = calls + n
            from:PushEvent("hit", 1)
        end,
    }):finish()
    app:finish()
    local group = kit.event:attach(owner, "ping")
    assert(group == kit.event:attach(owner, "ping"))
    source:PushEvent("hit", 0)
    source:PushEvent("hit", 2)
    assert(calls == 2 and not next(source.listeners.hit))
    local cancel = group:listen({ event = "fire", source = function() return source end, fn = entity.noop })
    source:Remove()
    assert(not cancel() and not next(group.pending))
    local off = group:listen({ event = "local", fn = function() calls = calls + 1 end })
    assert(group:emit("local") and calls == 3 and off() and not off())
    owner:Remove()
    assert(not group:emit("local") and not kit.event:find(owner, "ping"))
end)

test("event timers limit firings, support cancellation and ignore stale callbacks", function()
    local app, kit = setup()
    local owner, tasks = actor()
    local calls = 0
    local function tick(inst, n)
        assert(inst == owner)
        calls = calls + n
    end
    app:event():new():set_id("pulse"):add_timer({ delay = 0, fn = tick })
        :add_timer({ interval = 2, count = 2, fn = tick }):finish()
    app:finish()
    local group = kit.event:attach(owner, "pulse")
    assert(tasks[1].delay == 0 and tasks[2].delay == 2 and tasks[2].interval == 2)
    for _ = 1, 3 do tasks[1].fn() tasks[2].fn() end
    assert(calls == 4 and tasks[1].closed and tasks[2].closed)
    group:timer({ interval = 2, delay = 0, fn = tick })
    assert(group:detach() and not group:detach() and tasks[3].closed)
    tasks[3].fn()
    assert(calls == 4 and not group:timer({ delay = 1, fn = tick }))
end)

test("event attach failure removes earlier listeners", function()
    local app, kit = setup()
    local owner = actor()
    app:add("event", { id = "x", listeners = {
        { event = "first", fn = entity.noop },
        { event = "next", fn = entity.noop, source = function() return nil end },
    } })
    app:finish()
    test.raises("source", function() kit.event:attach(owner, "x") end)
    assert(not next(owner.listeners.first) and not kit.event:find(owner, "x"))
end)

local function merchant()
    local app, kit, env = setup()
    local owner, spawned = actor(), {}
    local bag = { goods = { twigs = 3 }, free = 3, itemslots = {} }
    owner.components.inventory = bag
    function env.SpawnPrefab(name)
        if name == "missing" then return nil end
        local item = entity.new()
        spawned[#spawned + 1] = item
        item.prefab = name
        if name ~= "tree" then item.components.inventoryitem = {} end
        item.components.stackable = { StackSize = function() return 1 end }
        item:ListenForEvent("onremove", function()
            if item.held then
                bag.goods[name] = bag.goods[name] - 1
                bag.free = bag.free + 1
            end
        end)
        return item
    end
    function bag:Has(name, n)
        local total = self.goods[name] or 0
        return total >= n, total
    end
    function bag:ConsumeByName(name, n) self.goods[name] = self.goods[name] - n end
    function bag:CanAcceptCount() return self.free end
    function bag:GetNextAvailableSlot() return 1, self.itemslots end
    function bag:GiveItem(item)
        if self.reject then return false end
        self.goods[item.prefab] = (self.goods[item.prefab] or 0) + 1
        self.free = self.free - 1
        item.held = true
        return 1
    end
    return app, kit.inventory, owner, bag, spawned, kit, env
end

test("inventory checks before pricing and delivery, holds per-owner lock", function()
    local app, api, inst, bag, spawned = merchant()
    local success = 0
    app:inventory():new():set_id("trade"):add_cost("twigs", 2):add_reward("flint", 2)
        :set_guard(function(_, target) return target == inst end)
        :set_on_success(function(owner)
            local ok, reason = api:consume(owner, "twigs")
            assert(not ok and reason == "busy")
            success = success + 1
        end):finish()
    app:finish()
    assert(api:count(inst, "twigs") == 3 and api:has(inst, "twigs", 3))
    assert(api:can_pay(inst, "trade") and not api:exchange(inst, "trade"))
    assert(#spawned == 0 and api:exchange(inst, "trade", inst))
    assert(not api:can_pay(inst, "trade") and not api:exchange(inst, "trade", inst))
    assert(success == 1 and #spawned == 2 and bag.goods.twigs == 1 and bag.goods.flint == 2)
    assert(api:consume(inst, "twigs") and not api:consume(inst, "twigs"))
    assert(api:give(inst, "rocks") and not api:give(inst, "rocks"))
    assert(bag.goods.rocks == 1)
    test.raises("amount", function() api:give(inst, "flint", false) end)
end)

test("inventory rolls back rejected, invalid or partial reward and retains payment", function()
    local app, api, inst, bag, spawned = merchant()
    app:add("inventory", { id = "trade", costs = { twigs = 2 }, rewards = { gold = 1, rocks = 1 } })
    app:finish()
    bag.free = 1
    local ok, why, name = api:exchange(inst, "trade")
    assert(not ok and why == "full" and name == "rocks" and bag.goods.gold == 0)
    assert(bag.goods.twigs == 3 and bag.free == 1)
    assert(not api:give(inst, "missing") and not api:give(inst, "tree"))
    bag.reject = true
    assert(not api:give(inst, "flint"))
    for _, item in ipairs(spawned) do assert(not item:IsValid()) end
    bag.reject = nil
    assert(api:give(inst, "flint"))
end)

test("inventory rollback removes only the merged unit from its original stack", function()
    local app, api, inst, bag = merchant()
    app:add("inventory", { id = "trade", costs = { twigs = 1 }, rewards = { gold = 1, missing = 1 } })
    app:finish()
    local stack = { size = 7 }
    function stack:StackSize() return self.size end
    function stack:SetStackSize(n) self.size = n end
    bag.itemslots[1] = actor()
    bag.itemslots[1].components.stackable = stack
    function bag.GiveItem(_, item)
        stack.size = stack.size + 1
        item:Remove()
        return 1
    end
    assert(not api:exchange(inst, "trade") and stack.size == 7 and bag.goods.twigs == 3)
end)

test("inventory callback failures unlock after cleanup, preserve committed exchange", function()
    local app, api, inst, bag, spawned = merchant()
    app:add("inventory", {
        id = "trade", costs = { twigs = 1 }, rewards = { gold = 1 }, on_success = function() error("log fail") end,
    })
    app:finish()
    local give = bag.GiveItem
    bag.GiveItem = function() error("give fail") end
    test.raises("give fail", function() api:exchange(inst, "trade") end)
    assert(not spawned[1]:IsValid() and bag.goods.twigs == 3)
    bag.GiveItem = give
    test.raises("log fail", function() api:exchange(inst, "trade") end)
    assert(bag.goods.twigs == 2 and bag.goods.gold == 1 and api:give(inst, "gold"))
end)

test("beacon ledger persists count and rebuilds two modifiers in either API style", function()
    local saved
    for _, chain in ipairs({ false, true }) do
        local app, _, owner, bag, _, kit, env = merchant()
        local trade = require("fk_beacon.runtime")(app, kit, chain)
        app:finish()
        local station = actor()
        station:AddTag("fk_beacon")
        function station.RemoveTag(inst, name) inst.tags[name] = nil end
        function station.AddComponent(inst, name)
            inst.components[name] = require("components/" .. name)(inst)
            inst.replica = { [name] = require("components/" .. name .. "_replica")(inst) }
        end
        env.hooks.fk_beacon(station)
        local ledger = station.components.fk_beacon_ledger
        local replica = kit.component:replica(station, "fk_beacon_ledger")
        assert(ledger and not replica:IsTrusted())
        if saved then
            ledger:OnLoad(saved)
        else
            bag.goods.twigs, bag.free = 5, 5
            for _ = 1, 5 do assert(trade(owner, station)) end
            assert(not trade(owner, station) and bag.goods.flint == 5)
            saved = ledger:OnSave()
        end
        assert(ledger.count == 5 and ledger.reputation:get() == 7 and replica:IsTrusted())
        local events = ledger.events
        station:Remove()
        assert(not events:emit("fk_beacon_trade") and not station:HasTag("fk_beacon_trusted"))
    end
end)

test("inventory: ordered reward ledger retries from the missing item after reload without double paying", function()
    local app, api, owner, bag, _, _, env = merchant()
    app:add("inventory", { id = "trade", costs = { twigs = 1 } }):finish()
    local book = api:ledger(owner, { "gold", "flint" })
    local items = { "gold", "flint", "flint" }
    assert(book:status(1) == "unknown" and book:enqueue(1, items))
    items[1] = "rocks"
    assert(not book:enqueue(1, items) and not book:enqueue(3, items))
    test.raises("reward", function() book:enqueue(2, { "rocks" }) end)
    local give = bag.GiveItem
    function bag:GiveItem(item)
        assert(not book:retry() and not book:enqueue(2, { "gold" }))
        if item.prefab == "flint" then error("delivery failed") end
        return give(self, item)
    end
    local ok, reason, err = book:retry()
    assert(not ok and reason == "error" and tostring(err):find("delivery failed"))
    assert(bag.goods.gold == 1 and book:pending_count() == 2 and book:status(1) == "pending")
    local saved = book:save()
    local copy = api:ledger(owner, { "gold", "flint" })
    assert(copy:load(saved))
    assert(copy:enqueue(2, { "gold" }))
    saved.pending[1].items[2] = "rocks"
    test.raises("reward", function() copy:load(saved) end)
    bag.GiveItem = give
    bag.free = 1
    ok, reason = copy:retry()
    assert(not ok and reason == "full" and copy:pending_count() == 2)
    bag.free = 3
    assert(copy:retry() and copy:retry() and bag.goods.gold == 2 and bag.goods.flint == 2)
    assert(copy:status(1) == "paid" and copy:status(2) == "paid" and not copy:enqueue(1, items))
    assert(#copy:save().pending == 0 and copy:pending_count() == 0)
    env.TheWorld.ismastersim = false
    assert(not api:ledger(owner, { "gold" }) and not copy:enqueue(3, { "gold" }) and not copy:retry())
end)

test("inventory: reward ledger bounds synchronous work, rejects damaged cursors and stale reload", function()
    local app, api, owner, bag = merchant()
    app:add("inventory", { id = "trade", costs = { twigs = 1 } }):finish()
    local book = api:ledger(owner, { "gold" })
    for _, state in ipairs({
        { last = 2, pending = { { id = 1, items = { "gold" }, index = 1 } } },
        { last = 1, pending = { { id = 1, items = { "gold" }, index = 2 } } },
        { last = 0, pending = { { id = 0, items = {}, index = 1 } } },
    }) do
        test.raises("reward", function() book:load(state) end)
        assert(book:pending_count() == 0 and book:status(1) == "unknown")
    end
    local rewards = {}
    for i = 1, 256 do rewards[i] = "gold" end
    bag.free = 300
    assert(book:enqueue(1, rewards) and book:enqueue(2, { "gold" }))
    local stale = book:save()
    local ok, reason = book:retry()
    assert(not ok and reason == "limit" and bag.goods.gold == 256)
    assert(book:status(1) == "paid" and book:status(2) == "pending" and book:pending_count() == 1)
    assert(not book:load(stale) and book:retry() and bag.goods.gold == 257)
end)
