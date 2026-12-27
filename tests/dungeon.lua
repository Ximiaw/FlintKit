local test = require("tests.test")
local mdst = require("mdst")
local Dungeon = require("mdst.dungeon")

local function entity(player)
    local inst = { events = {}, components = {}, Transform = {}, x = 0, z = 0, player = player }
    function inst:IsValid() return not self.removed end
    function inst:HasTag(tag) return self[tag] end
    function inst.Transform.GetWorldPosition() return inst.x, 0, inst.z end
    function inst:ListenForEvent(k, fn)
        self.events[k] = self.events[k] or {}
        self.events[k][fn] = true
    end
    function inst:RemoveEventCallback(k, fn)
        self.events[k][fn] = nil
        if not next(self.events[k]) then self.events[k] = nil end
    end
    function inst:PushEvent(k)
        for fn in pairs(self.events[k] or {}) do fn(self) end
    end
    function inst:Remove()
        assert(not self.removed)
        self:PushEvent("onremove")
        self.removed = true
    end
    function inst:DoPeriodicTask(dt, fn)
        assert(dt == .25 and (not self.task or self.task.cancelled))
        self.task = { step = fn, Cancel = function(t) t.cancelled = true end }
        return self.task
    end
    return inst
end

local function definition()
    local function start(inst, run, resume)
        run.runtime.actor = run:track(entity())
        if not resume then run.data.stats = { remaining = 4 } end
        if inst.broken then error("spawn failed") end
        return not inst.blocked
    end
    return {
        id = "crypt", radius = 12,
        rooms = {
            { id = "key", trigger = "opened", enter = start, limit = 10,
                accept = function(_, run, token) return token == run.runtime.actor end },
            { id = "gate", enter = start, limit = 30, tick = function(inst) return not inst.lost end },
        },
        reward = function(inst, run)
            assert(run.state == "won" and not run:enter() and not run:trigger("gate"))
            inst.awarded = (inst.awarded or 0) + 1
        end,
    }
end

local function fixture(c)
    local g = { TheWorld = { ismastersim = true }, time = 0 }
    g.GetTime = function() return g.time end
    local kit = Dungeon.adapter()
    mdst.new({GLOBAL = g}):use("dungeon", kit, 27):add("dungeon", c or definition()):finish()
    return kit, entity(true), g
end

test("dungeon: invalid rooms, duplicates and missing dependencies abort preflight", function()
    for _, bad in ipairs({
        function(c) c.id = "crypt" end,
        function(c) c.rooms[2].id = "key" end,
        function(c) c.rooms[2].limit = 0 end,
        function(c) c.rooms[1].tick = true end,
        function(c) c.rooms = {} end,
        function(c) c.radius = -1 end,
        function(c) c.repeatable = 1 end,
    }) do
        local kit, c = Dungeon.adapter(), definition()
        c.id = "b"
        bad(c)
        local app = mdst.new({GetTime = function() end}):use("dungeon", kit)
        app:add("dungeon", definition()):add("dungeon", c)
        test.raises("prepare dungeon[2]", function() app:finish() end)
        assert(not next(kit.definitions))
    end
    test.raises("missing DST API GetTime", function()
        mdst.new({}):use("dungeon", Dungeon.adapter()):add("dungeon", definition()):finish()
    end)
end)

test("dungeon: accepted trigger cleans the old room, stale timers and duplicate rewards are ignored", function()
    local kit, owner = fixture()
    local run = kit:attach(owner, "crypt")
    assert(run:enter() and not run:enter() and kit:attach(owner, "crypt") == run)
    local actor, task, ticket = run.runtime.actor, owner.task, run.ticket
    assert(actor.persists == false and not run:trigger("gate") and not run:trigger("opened", entity()))
    test.raises("invalid room entity", function() run:track(owner) end)
    assert(run:trigger("opened", actor) and task.cancelled and actor.removed)
    assert(run.index == 2 and run:remaining() == 30)
    owner.lost = true
    task.step()
    assert(not run:trigger("gate", nil, ticket) and run.state == "active")
    local gate = run.runtime.actor
    assert(run:trigger("gate") and gate.removed and owner.task.cancelled)
    assert(run.wins == 1 and owner.awarded == 1 and not run:enter() and not run:trigger("gate"))
    local other = kit:attach(entity(true), "crypt")
    assert(other:load(run:save()) and not other:enter() and not other.inst.awarded)
end)

test("dungeon: timeout on action, radius boundary, ghost, death, leave and retry", function()
    local kit, owner, g = fixture()
    local run = kit:attach(owner, "crypt")
    owner.playerghost = true
    assert(not run:enter())
    owner.playerghost = nil
    assert(run:enter())
    g.time = 10
    assert(not run:trigger("opened", run.runtime.actor) and run.reason == "timeout")
    assert(run:enter())
    owner.x = 12
    owner.task.step()
    assert(run.state == "active")
    owner.x = 12.1
    owner.task.step()
    assert(run.state == "failed" and run.reason == "outside" and not run:leave())
    assert(run:enter() and run:leave() and run.reason == "left")
    assert(run:enter())
    owner:PushEvent("death")
    assert(run.reason == "dead" and run.serial == 4)
    assert(run:enter() and run:trigger("opened", run.runtime.actor))
    owner.lost = true
    owner.task.step()
    assert(run.reason == "lost" and run.state == "failed")
end)

test("dungeon: validated snapshots pause and reconstruct temporary entities on resume", function()
    local kit, owner, g = fixture()
    local run = kit:attach(owner, "crypt")
    local idle = run:save()
    assert(run:enter())
    g.time = 4
    run.data.stats.remaining = 3
    local record = run:save()
    run.data.stats.remaining = 0
    assert(not run:load(idle) and run.state == "active" and not owner.task.cancelled)
    local other = kit:attach(entity(true), "crypt")
    record.left = 11
    test.raises("left", function() other:load(record) end)
    assert(other.state == "idle" and other.serial == 0)
    record.left = 6
    assert(other:load(record) and other.state == "paused" and not other.task)
    record.data.stats.remaining = 1
    assert(other.data.stats.remaining == 3)
    g.time = 60
    assert(other:enter() and other:remaining() == 6 and other.data.stats.remaining == 3)
    assert(other.runtime.actor ~= run.runtime.actor and other.serial == 1 and other.index == 1)
    local prev = other.runtime.actor
    assert(other:leave() and prev.removed and not run.runtime.actor.removed)
    run.data.loop = run.data
    test.raises("invalid room data", function() run:save() end)
end)

test("dungeon: failed spawns, runtime errors, repeatable claims and removal are isolated", function()
    local c = definition()
    c.repeatable = true
    local exits = {}
    c.rooms[1].exit = function(_, run) exits[#exits + 1] = run.runtime.actor end
    local kit, owner = fixture(c)
    local run = kit:attach(owner, "crypt")
    owner.blocked = true
    assert(not run:enter() and exits[1].removed and not owner.task)
    owner.blocked, owner.broken = nil, true
    test.raises("spawn failed", function() run:enter() end)
    assert(exits[2].removed and run.state == "failed")
    owner.broken = nil
    for i = 1, 2 do
        assert(run:enter() and run:trigger("opened", run.runtime.actor) and run:trigger("gate"))
        assert(not run:trigger("gate") and owner.awarded == i)
    end
    assert(run:enter())
    local guard = run.runtime.actor
    owner:Remove()
    run:detach()
    assert(owner.task.cancelled and not next(owner.events) and guard.removed and not kit.instances[owner])
end)

test("dungeon: client cannot bind, claim or spawn", function()
    local kit, owner, g = fixture()
    g.TheWorld.ismastersim = false
    local run, reason = kit:attach(owner, "crypt")
    assert(not run and reason == "client" and not next(owner.events))
    g.TheWorld.ismastersim = true
    run = kit:attach(owner, "crypt")
    g.TheWorld.ismastersim = false
    assert(not run:enter() and not run:trigger("gate") and not owner.task)
end)

local function guardian()
    local inst = entity()
    local function noop() end
    inst.entity = { AddTransform = noop, AddAnimState = noop, AddNetwork = noop, SetPristine = noop }
    inst.AnimState = {
        SetBank = noop, SetBuild = noop, PlayAnimation = noop, PushAnimation = noop,
        SetLightOverride = noop, SetAddColour = noop, SetMultColour = noop,
    }
    inst.Transform.SetFourFaced = noop
    inst.Transform.SetPosition = function(_, x, _, z) inst.x, inst.z = x, z end
    inst.FacePoint = noop
    function inst:AddTag(tag) self[tag] = true end
    function inst:GetDistanceSqToInst(other) return (self.x - other.x)^2 + (self.z - other.z)^2 end
    function inst.AddComponent(target, name)
        assert(name == "health")
        local hp = { IsInvincible = function() return false end }
        function hp:SetMaxHealth(max) self.max, self.currenthealth = max, max end
        function hp:SetPercent(p) self.currenthealth = self.max * p end
        function hp:IsDead() return self.currenthealth <= 0 end
        function hp:DoDelta(delta)
            self.currenthealth = math.max(0, self.currenthealth + delta)
            if self:IsDead() then inst:PushEvent("death") end
        end
        target.components.health = hp
    end
    return inst
end

test("expedition: two players have isolated guardians, AI ward, cooldown, resume and one clear each", function()
    local now, prefabs = 0, {}
    local function yes() return true end
    local g = {
        GetTime = function() return now end, STRINGS = {}, CreateEntity = guardian,
        TheWorld = { ismastersim = true, HasTag = yes, Map = {
            IsAboveGroundAtPoint = yes, IsPassableAtPoint = yes, GetPlatformAtPoint = function() end,
        } },
        TheSim = { FindEntities = function() return {} end },
        Prefab = function(id, fn) return { id = id, fn = fn } end,
        SpawnPrefab = function(id) return prefabs[id]() end,
    }
    local app, kit = mdst.new({ GLOBAL = g }):prefab_file("test_guardians"), {}
    for _, name in ipairs({ "ai", "dungeon", "combat" }) do
        kit[name] = require("mdst." .. name).adapter()
        app:use(name, kit[name], 27)
    end
    local demo = require("examples.expedition.scripts.fk_expedition.ruins")(app, kit, g)
    app:finish()
    local prefab = mdst.export("test_guardians")
    prefabs[prefab.id] = prefab.fn
    local a, b = entity(true), entity(true)
    assert(demo.enter(a) and demo.enter(b))
    local first = a.fk_ruins.runtime.guard
    local other = b.fk_ruins.runtime.guard
    assert(not kit.combat:hit("fk_ruin_strike", b, first))
    first.task.step()
    now = 3
    first.task.step()
    assert(first.fk_agent.target == a and first.fk_agent.state == "ward")
    local hit, hint = demo.strike(a)
    assert(hit and not demo.strike(a) and demo.status(a):find("防御"))
    assert(hint == "命中 " .. (80 - math.ceil(a.fk_ruins.data.hp)))
    assert(a.fk_ruins.data.hp > 48 and a.fk_ruins.data.hp < 80 and b.fk_ruins.data.hp == 80)
    local snap = demo.save(a)
    a:Remove()
    assert(first.removed and not other.removed)
    a = entity(true)
    assert(demo.load(a, snap) and demo.enter(a))
    assert(a.fk_ruins.data.hp == snap.data.hp)
    for _, p in ipairs({ a, b }) do
        local clears = 0
        p:ListenForEvent("fk_cleared", function() clears = clears + 1 end)
        p.fk_power = 30
        for _ = 1, 4 do
            now = now + 1
            assert(demo.strike(p))
        end
        assert(not demo.strike(p) and p.fk_ruins.wins == 1 and clears == 1)
    end
    assert(other.removed and other.task.cancelled and not next(other.events))
end)
