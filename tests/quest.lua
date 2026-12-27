local test = require("tests.test")
local mdst = require("mdst")
local Quest = require("mdst.quest")

local function player()
    local inst = { events = {} }
    function inst:IsValid() return not self.removed end
    function inst:HasTag(tag) return self[tag] end
    function inst:ListenForEvent(name, fn)
        self.events[name] = self.events[name] or {}
        table.insert(self.events[name], fn)
    end
    function inst:RemoveEventCallback(name, fn)
        local handlers = self.events[name]
        for i, f in ipairs(handlers) do
            if f == fn then table.remove(handlers, i) break end
        end
        if #handlers == 0 then self.events[name] = nil end
    end
    function inst:PushEvent(name, data)
        local calls = {}
        for i, f in ipairs(self.events[name] or {}) do calls[i] = f end
        for _, f in ipairs(calls) do f(self, data) end
    end
    return inst
end

local function fixture(config, client)
    local world = { ismastersim = not client }
    local app, adapter = mdst.new({ TheWorld = world }), Quest.adapter()
    config.id = "garden"
    config.objectives = config.objectives or { { id = "seed", count = 2, event = "plant" } }
    app:use("quest", adapter, 27):add("quest", config):finish()
    local p = player()
    return adapter:attach(p, "garden"), p, adapter, world
end

test("quest validates before registration and copies goal specs", function()
    for _, invalid in ipairs({
        { id = "first" }, { id = "second", repeatable = 1 }, { id = "second", reward = false },
        { id = "second", objectives = {} },
        { id = "second", objectives = { { id = "a" }, { id = "a" } } },
        { id = "second", objectives = { { id = "a", match = print } } },
        { id = "second", objectives = { { id = "a", count = 1.5 } } },
        { id = "second", objectives = { { id = "a", event = "onremove" } } },
    }) do
        local app, adapter = mdst.new({}), Quest.adapter()
        local goals = { { id = "a" } }
        if not invalid.objectives then invalid.objectives = goals end
        app:use("quest", adapter, 27):add("quest", { id = "first", objectives = goals }):add("quest", invalid)
        test.raises("prepare quest[2]", function() app:finish() end)
        assert(not next(adapter.definitions))
    end
    local spec = { id = "a", count = 2 }
    local quest = fixture({ objectives = { spec } })
    spec.count = 1
    assert(quest:accept() and quest:advance("a") and quest:state() == "active")
end)

test("quest applies event filters and grouped increments once per event", function()
    local changes = {}
    local q, p = fixture({
        objectives = {
            { id = "berries", count = 4, event = "pick", match = function(_, d)
                if d.item == "berries" then return d.count end
            end },
            { id = "fruit", count = 3, event = "pick", match = function(_, d) return d.fruit end },
            { id = "plant", event = "sow" },
        },
        on_change = function(_, action) changes[#changes + 1] = action end,
    })
    p:PushEvent("sow")
    assert(q:state() == "open" and q:accept() and not q:accept())
    p:PushEvent("pick", { item = "berries", count = 3, fruit = true })
    assert(q:progress("berries") == 3 and q:progress("fruit") == 1)
    test.raises("objective.match", function() p:PushEvent("pick", { item = "berries", count = 1, fruit = -1 }) end)
    assert(q:progress("berries") == 3 and not q:claim())
    p:PushEvent("pick", { item = "other", fruit = true })
    p:PushEvent("pick", { item = "berries", count = 7, fruit = true })
    assert(q:progress("berries") == 4 and q:state() == "active")
    p:PushEvent("sow")
    assert(q:state() == "ready" and not q:advance("plant"))
    assert(q:claim() and q:state() == "done" and not q:claim() and not q:accept())
    assert(table.concat(changes, ",") == "accept,progress,progress,progress,ready,claim")
end)

test("quest checks conditions, repeat rounds and locks recursive rewards", function()
    local paid = 0
    local q, p = fixture({
        repeatable = true,
        can_accept = function(inst) return inst.eligible, "level" end,
        can_claim = function(inst) return inst.ready, "space" end,
        reward = function(inst, rounds, task)
            assert(not task:claim() and not task:accept() and not task:load({}))
            assert(task:save().completed == rounds)
            inst:PushEvent("plant")
            paid = paid + 1
        end,
    })
    local ok, err = q:accept()
    assert(not ok and err == "level")
    p.eligible = true
    assert(q:accept() and q:advance("seed") and q:abandon())
    assert(q:progress("seed") == 0 and not q:abandon() and not q:advance("seed"))
    assert(q:accept() and not q:advance("other") and not q:advance("seed", 0) and not q:advance("seed", .5))
    assert(q:advance("seed", 2))
    ok, err = q:claim()
    assert(not ok and err == "space" and q:state() == "ready")
    p.ready = true
    assert(q:claim() and q:state() == "open" and q:completed() == 1 and not q:claim())
    assert(q:accept() and q:advance("seed", 99) and q:claim() and paid == 2)
end)

test("quest reserves a claim before a throwing reward, even across saves", function()
    local q = fixture({ reward = function() error("boom") end })
    assert(q:accept() and q:advance("seed", 2))
    test.raises("boom", function() q:claim() end)
    assert(q:state() == "done" and not q:claim())
    local restored = fixture({})
    assert(restored:load(q:save()) and restored:state() == "done" and not restored:claim())
end)

test("quest saves isolated progress and rejects invalid restores before replacing live state", function()
    local q = fixture({})
    assert(q:accept() and q:advance("seed"))
    local data, copy = q:save(), fixture({})
    assert(copy:load(data))
    data.counts.seed = 3
    test.raises("invalid objective", function() copy:load(data) end)
    data.counts.seed, data.completed = 1, 1
    test.raises("already complete", function() copy:load(data) end)
    assert(copy:progress("seed") == 1 and copy:advance("seed") and copy:state() == "ready")
    assert(q:progress("seed") == 1 and q:load(copy:save()) and q:claim() and q:completed() == 1)
end)

test("quest isolates players, rejects client and ghost updates and cleans listeners", function()
    local client, _, api = fixture({}, true)
    assert(not client and not api:attach(player(), "garden"))
    local q, p, adapter, world = fixture({})
    local other = adapter:attach(player(), "garden")
    assert(q == adapter:attach(p, "garden") and q ~= other and #p.events.plant == 1)
    p.playerghost = true
    assert(not q:accept())
    p.playerghost = nil
    assert(q:accept())
    world.ismastersim = false
    p:PushEvent("plant")
    assert(not q:load({}) and not q:advance("seed") and not q:abandon())
    world.ismastersim = true
    p:PushEvent("plant")
    assert(q:progress("seed") == 1 and other:progress("seed") == 0)
    p:PushEvent("onremove")
    assert(not next(p.events) and not q:detach() and not q:advance("seed"))
    p.removed = true
    assert(not adapter:attach(p, "garden"))
end)

test("expedition market and quest survive reload without replaying a clear or a trade", function()
    local G = { TheWorld = { ismastersim = true }, GetTime = function() return 0 end }
    local app = mdst.new(G)
    local kit = { quest = Quest.adapter(), economy = require("mdst.economy").adapter() }
    app:use("quest", kit.quest, 27):use("economy", kit.economy, 27)
    local store = require("mdst.foundations")(app, { "persistence" }).persistence
    app:add("persistence", { id = "town" })
    local town = require("fk_expedition.town")(app, kit, G)
    app:finish()
    local function reload(p, data)
        store:load_group({ shop = p.fk_shop, quest = p.fk_quest }, { "shop", "quest" }, data)
    end
    local xp = 0
    local function spawn()
        local p = player()
        p.fk_xp = function(n) xp = xp + n end
        town.init(p)
        return p
    end
    local p = spawn()
    town.init(p)
    assert(p.fk_shop:balance() == 60 and not town.sell(p, 1))
    assert(town.buy(p, 2) and town.buy(p, 3) and town.sell(p, 4) and p.fk_shop:balance() == 52)
    assert(p.fk_spend(1) and not p.fk_spend(1))
    p:PushEvent("fk_cleared")
    assert(not town.claim(p) and town.accept(p) and not town.claim(p))
    p:PushEvent("fk_cleared")
    local reloaded = spawn()
    reload(reloaded, town.save(p))
    assert(town.status(reloaded) == town.status(p) and not town.buy(reloaded, 3))
    local gain = reloaded.fk_xp
    reloaded.fk_xp = nil
    assert(not town.claim(reloaded) and reloaded.fk_quest:state() == "ready")
    reloaded.fk_xp = gain
    assert(town.claim(reloaded) and not town.claim(reloaded))
    assert(reloaded.fk_shop:balance() == 72 and xp == 30)
    reload(p, town.save(reloaded))
    assert(not town.claim(p) and xp == 30 and town.accept(p))
end)
