-- 每个应用维护独立伤害声明和防御状态，不修改原版 Combat 或 Health 类。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id damage crit_chance crit_multiplier penetration element mode guard stimuli"
)
local Defense = {}
Defense.__index = Defense
local Combat = {}
Combat.__index = Combat

local function number(value, default, label, min, max)
    if value == nil then return default end
    return check.number(value, label, min, max)
end

local function resistance(value)
    return check.number(value, "resistance", -1, 1)
end

local function copy_resistances(values)
    local copy = {}
    for key, value in pairs(check.type(values, "table", "resistances")) do
        copy[check.id(key, "element")] = resistance(value)
    end
    return copy
end

local function writable(self)
    assert(not self.closed and self.owner.ctx:need("TheWorld").ismastersim, "inactive defense")
end

function Defense:set_armor(value)
    writable(self)
    self.armor = check.number(value, "armor", 0, 1)
end

function Defense:set_resistance(element, value)
    writable(self)
    self.resistances[check.id(element, "element")] = resistance(value)
end

function Defense:shield()
    return self.points
end

function Defense:set_shield(value)
    writable(self)
    self.points = check.number(value, "shield", 0)
end

function Defense:save()
    return { armor = self.armor, resistances = copy_resistances(self.resistances), shield = self.points }
end

function Defense:prepare_load(data)
    writable(self)
    check.type(data, "table", "defense")
    local armor = check.number(data.armor, "armor", 0, 1)
    local points = check.number(data.shield, "shield", 0)
    return { set = { armor = armor, points = points, resistances = copy_resistances(data.resistances) } }
end

Defense.load = require("mdst.persistence_group").load

function Defense:detach()
    if self.closed then return end
    self.closed = true
    self.owner.instances[self.inst] = nil
    self.inst:RemoveEventCallback("onremove", self.remove)
end

function Combat:attach(inst)
    assert(self.ctx, "register combat definitions first")
    if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
    if not inst or not inst:IsValid() then return nil, "invalid_target" end
    if self.instances[inst] then return self.instances[inst] end
    local defense = setmetatable({
        inst = inst, owner = self, points = 0, armor = 0, resistances = {},
    }, Defense)
    defense.remove = function() defense:detach() end
    inst:ListenForEvent("onremove", defense.remove)
    self.instances[inst] = defense
    return defense
end

-- 计算不改变目标状态。显式传入 roll 可复现实测结果。
local function resolve(c, defense, options, roll)
    local multiplier = number(options.multiplier, 1, "multiplier", 0)
    local bonus = number(options.bonus, 0, "bonus")
    local raw = math.max(0, c.damage + bonus) * multiplier
    local critical = c.crit_chance == 1 or roll < c.crit_chance
    if critical then raw = raw * c.crit_multiplier end
    check.number(raw, "raw damage", 0)
    local reduced, absorbed = raw, 0
    if defense then
        if c.mode ~= "pure" then
            local armor = defense.armor * (1 - c.penetration)
            local resist = defense.resistances[c.element] or 0
            reduced = check.number(raw * (1 - armor) * (1 - resist), "resolved damage", 0)
        end
        absorbed = math.min(reduced, defense.points)
    end
    return {
        id = c.id, element = c.element, mode = c.mode, critical = critical, raw = raw,
        absorbed = absorbed, damage = reduced - absorbed,
    }
end

function Combat:preview(id, target, options, roll)
    local c = assert(self.definitions[id], "unknown attack")
    if roll == nil then roll = c.crit_chance > 0 and c.crit_chance < 1 and self.random() or 0 end
    return resolve(c, self.instances[target], options or {}, check.number(roll, "roll", 0, 1))
end

local function valid_target(target)
    return target and target:IsValid() and not target:HasTag("playerghost")
        and not target:HasTag("INLIMBO") and not target.is_teleporting
end

function Combat:hit(id, attacker, target, options)
    assert(self.ctx, "register combat definitions first")
    if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
    local c = self.definitions[id]
    if not c then return nil, "unknown_attack" end
    if attacker and not attacker:IsValid() then return nil, "invalid_attacker" end
    if not valid_target(target) then return nil, "invalid_target" end
    local health = target.components.health
    if not health or health:IsDead() then return nil, "invalid_target" end
    if health:IsInvincible() then return nil, "invincible" end
    if attacker and attacker ~= target and attacker.isplayer and target.isplayer
        and not self.ctx:need("TheNet"):GetPVPEnabled() then return nil, "pvp_disabled" end
    if c.mode == "attack" then
        if not attacker or not attacker.components.combat then return nil, "invalid_attacker" end
        if not target.components.combat or not attacker.components.combat:CanTarget(target) then
            return nil, "invalid_target"
        end
    end
    if c.guard and not c.guard(attacker, target, options) then return nil, "denied" end

    local result = self:preview(id, target, options)
    local defense = self.instances[target]
    -- 先扣盾再交给引擎，避免原生回调重入时复用同一份护盾。
    if result.absorbed > 0 then defense.points = defense.points - result.absorbed end
    local before = health.currenthealth
    if result.damage > 0 then
        if c.mode == "attack" then
            target.components.combat:GetAttacked(attacker, result.damage, nil, c.stimuli)
        else
            health:DoDelta(-result.damage, false, id, false, attacker, c.mode == "pure")
        end
    end
    result.actual = math.max(0, before - health.currenthealth)
    result.attacker = attacker
    if target:IsValid() then target:PushEvent("mdst_damage", result) end
    return result
end

function Combat.adapter(random)
    local adapter = setmetatable({
        definitions = {}, instances = setmetatable({}, { __mode = "kv" }),
        random = random == nil and math.random or check.type(random, "function", "random"),
    }, Combat)
    function adapter.prepare(ctx, c)
        check.id(c.id, "combat.id")
        ctx:claim("combat", c.id)
        check.number(c.damage, "damage", 0)
        c.crit_chance = number(c.crit_chance, 0, "crit_chance", 0, 1)
        c.crit_multiplier = number(c.crit_multiplier, 2, "crit_multiplier", 1)
        c.penetration = number(c.penetration, 0, "penetration", 0, 1)
        if c.element == nil then c.element = "physical" end
        check.id(c.element, "element")
        if c.mode == nil then c.mode = "direct" end
        assert(c.mode == "attack" or c.mode == "direct" or c.mode == "pure", "invalid combat mode")
        if c.guard ~= nil then check.type(c.guard, "function", "guard") end
        if c.stimuli ~= nil then
            check.string(c.stimuli, "stimuli")
            assert(c.mode == "attack", "stimuli requires attack mode")
        end
        assert(not adapter.ctx or adapter.ctx == ctx, "combat adapter already used")
        return function()
            adapter.ctx = ctx
            adapter.definitions[c.id] = c
        end
    end
    adapter.methods = methods
    return adapter
end

return Combat
