local test = require("tests.test")
local mdst = require("mdst")
local Combat = require("mdst.combat")

local function entity()
    local inst = { events = {}, tags = {}, components = {} }
    function inst:IsValid() return not self.removed end
    function inst:HasTag(name) return self.tags[name] end
    function inst:ListenForEvent(id, fn) assert(not self.events[id]) self.events[id] = fn end
    function inst:RemoveEventCallback(id, fn) assert(self.events[id] == fn) self.events[id] = nil end
    function inst:PushEvent(id, data)
        self.last = id
        if self.events[id] then self.events[id](self, data) end
    end
    local health = { currenthealth = 100 }
    function health:IsDead() return self.currenthealth <= 0 end
    function health:IsInvincible() return self.immune end
    function health:DoDelta(delta, _, cause, ignore, attacker, pure)
        assert(delta < 0 and not ignore)
        self.cause, self.attacker, self.pure = cause, attacker, pure
        self.currenthealth = math.max(0, self.currenthealth + delta * (pure and 1 or .5))
    end
    local combat = {}
    function combat:CanTarget(target) return not self.blocked and target ~= inst end
    function combat:GetAttacked(attacker, amount, _, stimuli)
        self.source, self.amount, self.stimuli = attacker, amount, stimuli
        health.currenthealth = health.currenthealth - amount / 4
    end
    inst.components.health, inst.components.combat = health, combat
    return inst
end

local function fixture()
    local g = { TheWorld = { ismastersim = true }, TheNet = { GetPVPEnabled = function() return false end } }
    local combat = Combat.adapter(function() return .249 end)
    local app = mdst.new({ GLOBAL = g }):use("combat", combat, 23)
    app:add("combat", {
        id = "light", element = "sun", damage = 20, crit_chance = .25, crit_multiplier = 2, penetration = .5,
    })
    app:add("combat", { id = "beam", damage = 45, mode = "pure" })
    app:add("combat", { id = "hit", damage = 20, mode = "attack", stimuli = "electric" })
    app:add("combat", { id = "safe", damage = 20, guard = function(_, target) return target.allowed end })
    app:prepare()
    assert(not next(combat.definitions))
    app:finish()
    return combat, g, entity(), entity()
end

test("combat: invalid or duplicate attack definitions never register partially", function()
    for _, bad in ipairs({
        { id = "ok", damage = 12 }, { id = "bad", damage = -1 },
        { id = "bad", damage = 12, crit_chance = 1.1 }, { id = "bad", damage = 12, guard = false },
        { id = "bad", damage = 12, penetration = -1 }, { id = "bad", damage = math.huge },
        { id = "bad", damage = 1, mode = "maybe" }, { id = "bad", damage = 1, stimuli = "ice" },
    }) do
        local adapter = Combat.adapter()
        local app = mdst.new({}):use("combat", adapter)
        app:add("combat", { id = "ok", damage = 1 }):add("combat", bad)
        test.raises("prepare combat[2]", function() app:finish() end)
        assert(not next(adapter.definitions))
    end
end)

test("combat: damage order, preview, crit cutoff and no mutation during calculation", function()
    local combat, _, attacker, target = fixture()
    local defense = combat:attach(target)
    defense:set_armor(.5)
    defense:set_resistance("sun", .25)
    defense:set_shield(10)
    local opts = { multiplier = 2, bonus = 4 }
    local estimate = combat:preview("light", target, opts, .25)
    assert(not estimate.critical and estimate.raw == 48 and estimate.damage == 17)
    assert(defense:shield() == 10 and not target.last)
    local r = combat:hit("light", attacker, target, opts)
    assert(r.critical and r.raw == 96 and r.damage == 44 and r.absorbed == 10)
    assert(r.actual == 22 and r.element == "sun" and defense:shield() == 0)
    assert(target.components.health.attacker == attacker and target.last == "mdst_damage")
    defense:set_resistance("sun", -1)
    assert(combat:preview("light", target, {}, 0).damage == 60)
end)

test("combat: direct immunity, shield consumption and pure damage caps", function()
    local combat, _, attacker, target = fixture()
    local d = combat:attach(target)
    d:set_armor(1)
    d:set_resistance("sun", 1)
    d:set_shield(50)
    assert(combat:hit("light", attacker, target).absorbed == 0 and d:shield() == 50)
    local hp = target.components.health
    hp.immune = true
    assert(not combat:hit("beam", attacker, target) and d:shield() == 50)
    hp.immune = nil
    assert(combat:hit("beam", attacker, target).damage == 0 and not hp.cause and d:shield() == 5)
    hp.currenthealth = 12
    local result = combat:hit("beam", nil, target)
    assert(result.actual == 12 and result.damage == 40 and hp.pure and hp.cause == "beam")
    assert(not combat:hit("beam", nil, target))
end)

test("combat: native attacks validate targets before spending shield and forward stimuli", function()
    local combat, _, attacker, target = fixture()
    local d = combat:attach(target)
    d:set_shield(4)
    attacker.components.combat.blocked = true
    assert(not combat:hit("hit", attacker, target) and not combat:hit("hit", nil, target))
    assert(not combat:hit("safe", attacker, target) and d:shield() == 4)
    attacker.components.combat.blocked = false
    local r = combat:hit("hit", attacker, target)
    local native = target.components.combat
    assert(r.damage == 16 and r.actual == 4 and native.source == attacker and native.stimuli == "electric")
end)

test("combat: snapshot isolation, atomic validation, duplicate attachment and cleanup", function()
    local combat, _, _, target = fixture()
    local d = combat:attach(target)
    assert(d == combat:attach(target))
    d:set_shield(12)
    d:set_resistance("sun", .5)
    local snapshot = d:save()
    d:set_shield(9)
    d:set_resistance("sun", 0)
    assert(snapshot.resistances.sun == .5 and d:load(snapshot))
    snapshot.resistances.sun, snapshot.shield = 2, 0
    test.raises("resistance", function() d:load(snapshot) end)
    assert(d:shield() == 12 and d:save().resistances.sun == .5)
    target:PushEvent("onremove")
    d:detach()
    assert(not combat.instances[target] and not next(target.events))
    test.raises("inactive defense", function() d:set_shield(1) end)
end)

test("combat: invalid, ghost, PvP disabled and client calls preserve all state", function()
    local combat, g, attacker, target = fixture()
    assert(not combat:hit("bad", attacker, target))
    target.tags.playerghost = true
    assert(not combat:hit("light", attacker, target))
    target.tags.playerghost = nil
    attacker.isplayer, target.isplayer = true, true
    local _, reason = combat:hit("light", attacker, target)
    assert(reason == "pvp_disabled")
    g.TheWorld.ismastersim = false
    assert(not combat:attach(target) and not combat:hit("beam", nil, target))
    assert(not target.last and not next(target.events) and target.components.health.currenthealth == 100)
end)
