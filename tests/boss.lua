local test = require("tests.test")
local mdst = require("mdst")
local Boss = require("mdst.boss")

local function entity(x)
    local inst = { x = x, tags = {}, events = {}, tasks = {}, components = {} }
    function inst:IsValid() return not self.removed end
    function inst:HasTag(tag) return self.tags[tag] end
    function inst:GetDistanceSqToInst(other) return (self.x - other.x)^2 end
    function inst:ListenForEvent(name, fn)
        self.events[name] = self.events[name] or {}
        self.events[name][fn] = true
    end
    function inst:RemoveEventCallback(name, fn)
        assert(self.events[name][fn])
        self.events[name][fn] = nil
        if not next(self.events[name]) then self.events[name] = nil end
    end
    function inst:PushEvent(name, data)
        for fn in pairs(self.events[name] or {}) do fn(self, data) end
    end
    function inst:DoPeriodicTask(period, fn)
        assert(period == .25)
        local task = { fn = fn, Cancel = function(t) t.cancelled = true end }
        self.tasks[#self.tasks + 1] = task
        return task
    end
    local health = { currenthealth = 100 }
    function health:IsDead() return self.currenthealth <= 0 end
    function health.IsInvincible() return false end
    function health:GetPercent() return self.currenthealth / 100 end
    function health:DoDelta(delta)
        self.currenthealth = self.currenthealth + delta
        if self:IsDead() then inst:PushEvent("death") end
        inst:PushEvent("healthdelta")
    end
    inst.components.health = health
    return inst
end

local function definition(history)
    local function log(message) history[#history + 1] = message end
    return {
        id = "sentinel", range = 10, enrage_after = 6,
        phases = {
            { at = 1, interval = 2, skills = { "zap", "rush" } },
            { at = .5, interval = 1, skills = { "rush" } },
            { at = .2, interval = 1, skills = { "zap" } },
        },
        skills = {
            zap = function(_, target) log("zap" .. target.x) end,
            rush = function(_, target) log("rush" .. target.x) end,
        },
        on_phase = function(_, i) log("phase" .. i) end,
        on_enrage = function() log("rage") end,
        on_victory = function() log("win") end,
    }
end

local function fixture(auto)
    local history, now = {}, 0
    local inst, near, far = entity(0), entity(2), entity(8)
    local g = { TheWorld = { ismastersim = true }, AllPlayers = { far, near }, GetTime = function() return now end }
    local bosses = Boss.adapter()
    local c = definition(history)
    c.auto_target = auto
    local app = mdst.new({ GLOBAL = g }):use("boss", bosses, 26)
    app:add("boss", c):prepare()
    c.phases[1].skills[1] = "bad"
    assert(not next(bosses.definitions))
    app:finish()
    local function advance(dt)
        now = now + dt
        local task = inst.tasks[#inst.tasks]
        if task and not task.cancelled then task.fn() end
    end
    return bosses, inst, near, far, history, advance, g
end

test("boss: phase and skill preflight rejects invalid declarations before registration", function()
    for _, bad in ipairs({
        function(c) c.id = "other" end,
        function(c) c.phases[1].at = .9 end,
        function(c) c.phases[2].at = 1 end,
        function(c) c.phases[3].interval = 0 end,
        function(c) c.phases[3].skills = {} end,
        function(c) c.phases[1].skills[1] = "missing" end,
        function(c) c.range = 0 end,
        function(c) c.on_enrage = true end,
        function(c) c.auto_target = 1 end,
    }) do
        local bosses, first, second = Boss.adapter(), definition({}), definition({})
        first.id = "other"
        bad(second)
        local app = mdst.new({ GetTime = function() return 0 end }):use("boss", bosses)
        app:add("boss", first):add("boss", second)
        test.raises("prepare boss[2]", function() app:finish() end)
        assert(not next(bosses.definitions))
    end
end)

test("boss: stable threat ties, native attacks, invalidation and automatic target fallback", function()
    local bosses, inst, near, far, history, advance = fixture(true)
    local ctl = bosses:attach(inst, "sentinel")
    assert(ctl == bosses:attach(inst, "sentinel") and #inst.tasks == 1 and ctl:target() == near)
    inst:PushEvent("attacked", { attacker = far, damageresolved = 3 })
    assert(ctl:add_threat(near, 3) and ctl:target() == far)
    assert(ctl:add_threat(near, 1) and ctl:target() == near)
    ctl:forget(near)
    advance(2)
    assert(history[1] == "zap8")
    far.x = 11
    assert(ctl:target() == near and not ctl:add_threat(far, 1))
    near.tags.playerghost = true
    advance(120)
    assert(not ctl:target() and ctl.elapsed == 2)
    near.tags.playerghost, near.removed = nil, true
    assert(not ctl:target())
end)

test("boss: thresholds are inclusive, healing never regresses phases, jumps skip intermediate callbacks", function()
    local bosses, inst, near, _, history, advance = fixture()
    local ctl = bosses:attach(inst, "sentinel")
    ctl:add_threat(near, 2)
    local hp = inst.components.health
    hp:DoDelta(-50)
    hp:DoDelta(20)
    assert(ctl.phase == 2)
    advance(1)
    hp:DoDelta(-50)
    advance(1)
    assert(table.concat(history, ",") == "phase2,rush2,phase3,zap2")
    local second = entity(0)
    local other = bosses:attach(second, "sentinel")
    second.components.health:DoDelta(-90)
    assert(other.phase == 3 and history[5] == "phase3" and #history == 5)
end)

test("boss: manual aggro, pause, rotation, enrage and no burst after lag", function()
    local bosses, inst, near, _, history, advance = fixture()
    local ctl = bosses:attach(inst, "sentinel")
    assert(not ctl.task)
    ctl:add_threat(near, 1)
    advance(2)
    advance(2)
    ctl:forget(near)
    advance(30)
    assert(ctl.elapsed == 4 and not ctl.task)
    ctl:add_threat(near, 2)
    advance(2)
    advance(1)
    advance(60)
    assert(ctl.enraged and table.concat(history, ",") == "zap2,rush2,rage,zap2,rush2,zap2")
end)

test("boss: snapshot resumes remaining rotation, failed loads preserve state and victory stays terminal", function()
    local bosses, inst, near, _, history, advance = fixture()
    local ctl = bosses:attach(inst, "sentinel")
    ctl:add_threat(near, 1)
    advance(2)
    advance(.5)
    local snap = ctl:save()
    assert(snap.cursor == 2 and snap.remaining == 1.5)
    snap.cursor = 3
    test.raises("cursor", function() ctl:load(snap) end)
    assert(not ctl.task.cancelled and ctl:target() == near)
    snap.cursor = 2
    ctl:detach()
    ctl:detach()
    assert(not next(inst.events) and inst.tasks[1].cancelled)
    local again = bosses:attach(inst, "sentinel")
    assert(again:load(snap) and not again:target())
    again:add_threat(near, 1)
    advance(1.25)
    assert(#history == 1)
    advance(.25)
    inst.components.health:DoDelta(-100)
    inst:PushEvent("death")
    advance(30)
    assert(again.won and not again.task and not again:add_threat(near, 2))
    assert(table.concat(history, ",") == "zap2,rush2,win")
    test.raises("cannot reopen", function() again:load(snap) end)
    local restored = bosses:attach(entity(0), "sentinel")
    assert(restored:load(again:save()) and restored.won and #history == 3)
end)

test("boss: client isolation and removal cancel active tasks and listeners", function()
    local bosses, inst, near, _, history, advance, g = fixture(true)
    g.TheWorld.ismastersim = false
    local result, reason = bosses:attach(inst, "sentinel")
    assert(not result and reason == "client" and not next(inst.events) and #inst.tasks == 0)
    g.TheWorld.ismastersim = true
    local ctl = bosses:attach(inst, "sentinel")
    inst:PushEvent("onremove")
    advance(10)
    assert(ctl.closed and not ctl:add_threat(near, 3) and not next(inst.events) and #history == 0)
    assert(inst.tasks[1].cancelled and not bosses.instances[inst])
end)

test("boss and combat: consumed shields and direct damage generate threat without duplicate native hits", function()
    local bosses, inst, near, far, _, _, g = fixture()
    local ctl = bosses:attach(inst, "sentinel")
    local combat = require("mdst.combat").adapter()
    mdst.new({ GLOBAL = g }):use("combat", combat):add("combat", { id = "zap", damage = 20 }):finish()
    local shield = combat:attach(inst)
    shield:set_shield(25)
    assert(combat:hit("zap", near, inst).actual == 0 and ctl:target() == near)
    assert(combat:hit("zap", far, inst).actual == 15 and ctl:target() == near)
    inst:PushEvent("attacked", { attacker = near, damage = 10 })
    inst:PushEvent("mdst_damage", { attacker = near, damage = 10, actual = 10, absorbed = 0, mode = "attack" })
    ctl:add_threat(far, 11)
    assert(ctl:target() == far)
end)
