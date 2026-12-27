-- 调度使用模拟时间，技能回调可直接调用 mdst.skill 或原生接口。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id range auto_target enrage_after enrage_multiplier can_target on_phase "
        .. "on_enrage on_victory phases skills",
    { phase = "phases" },
    { skill = "skills" }
)
local Boss, Encounter = {}, {}
Boss.__index, Encounter.__index = Boss, Encounter
local STEP = .25

local function positive(n, label)
    assert(check.number(n, label) > 0, label .. " must be positive")
    return n
end

local function validate(c)
    check.id(c.id, "boss.id")
    c.range = c.range == nil and 20 or positive(c.range, "range")
    if c.auto_target ~= nil then check.type(c.auto_target, "boolean", "auto_target") end
    if c.enrage_after ~= nil then positive(c.enrage_after, "enrage_after") end
    if c.enrage_multiplier == nil then c.enrage_multiplier = .5 end
    positive(c.enrage_multiplier, "enrage_multiplier")
    for _, name in ipairs({ "can_target", "on_phase", "on_victory", "on_enrage" }) do
        if c[name] ~= nil then check.type(c[name], "function", name) end
    end

    local skills, phases = {}, {}
    for id, fn in pairs(check.type(c.skills, "table", "skills")) do
        skills[check.id(id, "skill")] = check.type(fn, "function", "skill")
    end
    for i, phase in ipairs(check.list(c.phases, "phases")) do
        check.type(phase, "table", "phase")
        local at = positive(phase.at, "phase.at")
        if i == 1 then assert(at == 1, "first phase must start at 1")
        else assert(at < phases[i - 1].at, "phase thresholds must decrease") end
        local sequence = {}
        for j, id in ipairs(check.list(phase.skills, "phase.skills")) do
            assert(skills[id], "unknown skill " .. tostring(id))
            sequence[j] = id
        end
        assert(#sequence > 0, "empty skill sequence")
        phases[i] = { at = at, skills = sequence, interval = positive(phase.interval, "phase.interval") }
    end
    assert(#phases > 0, "empty phases")
    c.phases, c.skills = phases, skills
end

local function active(self)
    return not self.closed and not self.won and self.owner.ctx:need("TheWorld").ismastersim
end

local function phase_at(self)
    local hp = self.inst.components.health:GetPercent()
    for i = #self.config.phases, 2, -1 do
        if hp <= self.config.phases[i].at then return i end
    end
    return 1
end

local function interval(self)
    return self.config.phases[self.phase].interval * (self.enraged and self.config.enrage_multiplier or 1)
end

local function phase_change(self)
    if not active(self) or self.inst.components.health:IsDead() then return end
    local next_phase = phase_at(self)
    if next_phase > self.phase then
        self.phase = next_phase
        self.cursor, self.remaining = 1, interval(self)
        if self.config.on_phase then self.config.on_phase(self.inst, self.phase, self) end
    end
end

local function eligible(self, target)
    if not target or target == self.inst or not target:IsValid() or target:HasTag("playerghost")
        or target:HasTag("INLIMBO") or target:HasTag("notarget") then return false end
    local hp = target.components.health
    if not hp or hp:IsDead() or self.inst:GetDistanceSqToInst(target) > self.config.range ^ 2 then return false end
    return not self.config.can_target or self.config.can_target(self.inst, target, self)
end

-- 分数相同时保留先进入仇恨表的目标。自动索敌只在没有合格仇恨目标时启用。
function Encounter:target()
    if not active(self) then return end
    local selected, best
    for target, t in pairs(self.threat) do
        if not eligible(self, target) then
            self.threat[target] = nil
        elseif not best or t.score > best.score or t.score == best.score and t.order < best.order then
            selected, best = target, t
        end
    end
    if self.config.auto_target and not selected then
        local shortest = math.huge
        for _, player in ipairs(self.owner.ctx:need("AllPlayers")) do
            if eligible(self, player) then
                local distance = self.inst:GetDistanceSqToInst(player)
                if distance < shortest then selected, shortest = player, distance end
            end
        end
    end
    return selected
end

local function stop(self)
    if self.task then self.task:Cancel() end
    self.task = nil
end

local function update(self)
    if not active(self) then return end
    local now = self.now()
    local dt = math.max(0, now - self.last)
    self.last = now
    local target = self:target()
    if not target then
        if not self.config.auto_target then stop(self) end
        return
    end
    self.elapsed = self.elapsed + dt
    self.remaining = math.max(0, self.remaining - dt)
    local c = self.config
    if not self.enraged and c.enrage_after and self.elapsed >= c.enrage_after then
        self.enraged = true
        self.remaining = self.remaining * c.enrage_multiplier
        if c.on_enrage then c.on_enrage(self.inst, self) end
        if not active(self) or not eligible(self, target) then return end
    end
    -- 卡顿后每次最多施放一次，技能可能反过来杀死或移除施放者。
    if self.remaining == 0 then
        local skills = c.phases[self.phase].skills
        local id = skills[self.cursor]
        self.cursor, self.remaining = self.cursor % #skills + 1, interval(self)
        c.skills[id](self.inst, target, self)
    end
end

local function start(self)
    if self.task or not active(self) then return end
    self.last = self.now()
    self.task = self.inst:DoPeriodicTask(STEP, function() update(self) end, STEP)
end

function Encounter:add_threat(target, amount)
    if not active(self) or not eligible(self, target) then return false end
    positive(amount, "threat")
    local t = self.threat[target]
    if not t then
        self.order = self.order + 1
        t = { score = 0, order = self.order }
        self.threat[target] = t
    end
    t.score = positive(t.score + amount, "total threat")
    start(self)
    return true
end

function Encounter:forget(target)
    self.threat[target] = nil
end

local function victory(self)
    if not active(self) then return end
    self.won, self.threat = true, {}
    stop(self)
    if self.config.on_victory then self.config.on_victory(self.inst, self) end
end

function Encounter:save()
    return {
        id = self.config.id, phase = self.phase, cursor = self.cursor, remaining = self.remaining,
        elapsed = self.elapsed, enraged = self.enraged, won = self.won,
    }
end

function Encounter:prepare_load(data)
    assert(not self.closed and self.owner.ctx:need("TheWorld").ismastersim, "inactive encounter")
    check.type(data, "table", "encounter")
    assert(data.id == self.config.id, "wrong boss id")
    local phase = self.config.phases[check.number(data.phase, "phase", 1)]
    assert(phase, "unknown phase")
    assert(phase.skills[check.number(data.cursor, "cursor", 1)], "unknown cursor")
    check.number(data.remaining, "remaining", 0)
    check.number(data.elapsed, "elapsed", 0)
    check.type(data.enraged, "boolean", "enraged")
    check.type(data.won, "boolean", "won")
    assert(not self.won or data.won, "cannot reopen defeated encounter")
    return {
        set = {
            threat = {}, order = 0, phase = data.phase, cursor = data.cursor, remaining = data.remaining,
            elapsed = data.elapsed, enraged = data.enraged, won = data.won,
        },
        notify = function()
            stop(self)
            if self.config.auto_target then start(self) end
        end,
    }
end

Encounter.load = require("mdst.persistence_group").load

function Encounter:detach()
    if self.closed then return end
    self.closed, self.threat = true, {}
    stop(self)
    for event, fn in pairs(self.listeners) do self.inst:RemoveEventCallback(event, fn) end
    self.owner.instances[self.inst] = nil
end

function Boss:attach(inst, id)
    assert(self.ctx, "register boss definitions first")
    if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
    local config = assert(self.definitions[id], "unknown boss")
    if not inst or not inst:IsValid() or not inst.components.health then return nil, "invalid_boss" end
    local existing = self.instances[inst]
    if existing then
        assert(existing.config == config, "boss already attached")
        return existing
    end
    local encounter = setmetatable({
        inst = inst, owner = self, config = config, now = self.now,
        threat = {}, order = 0, elapsed = 0, enraged = false, won = inst.components.health:IsDead(), cursor = 1,
    }, Encounter)
    encounter.phase = phase_at(encounter)
    encounter.remaining = interval(encounter)
    encounter.listeners = {
        onremove = function() encounter:detach() end,
        healthdelta = function() phase_change(encounter) end,
        death = function() victory(encounter) end,
        attacked = function(_, data)
            if data then encounter:add_threat(data.attacker, math.max(1, data.damageresolved or data.damage or 0)) end
        end,
        mdst_damage = function(_, data)
            -- 普攻路径已由原生 attacked 记账。直伤及完全吸收的攻击需要单独记录。
            if data and (data.mode ~= "attack" or data.damage == 0) and data.actual + data.absorbed > 0 then
                encounter:add_threat(data.attacker, data.actual + data.absorbed)
            end
        end,
    }
    for event, fn in pairs(encounter.listeners) do inst:ListenForEvent(event, fn) end
    self.instances[inst] = encounter
    if config.auto_target then start(encounter) end
    return encounter
end

function Boss.adapter()
    local adapter = setmetatable({ definitions = {}, instances = setmetatable({}, { __mode = "kv" }) }, Boss)
    function adapter.prepare(ctx, c)
        validate(c)
        ctx:claim("boss", c.id)
        local now = ctx:api("GetTime")
        assert(not adapter.ctx or adapter.ctx == ctx, "boss adapter already used")
        return function()
            adapter.ctx, adapter.now = ctx, now
            adapter.definitions[c.id] = c
        end
    end
    adapter.methods = methods
    return adapter
end

return Boss
