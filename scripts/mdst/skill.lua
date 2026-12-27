-- 主动、被动共用一次释放流程。冷却按游戏时间懒计算，无需常驻更新任务。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id cast can_cast event cooldown enabled persist cost",
    nil,
    { cost = "cost" }
)
local Skill = {}
local Controller = {}
Controller.__index = Controller

local resources = { "health", "hunger", "sanity" }
local fields = { health = "currenthealth", hunger = "current", sanity = "current" }

local function validate(c)
    check.id(c.id, "skill.id")
    check.type(c.cast, "function", "skill.cast")
    if c.can_cast ~= nil then check.type(c.can_cast, "function", "skill.can_cast") end
    if c.event ~= nil then
        check.string(c.event, "skill.event")
        assert(c.event ~= "onremove", "skill.event cannot be onremove")
    end
    if c.cooldown == nil then c.cooldown = 0 end
    check.number(c.cooldown, "cooldown", 0)
    for _, key in ipairs({ "enabled", "persist" }) do
        if c[key] ~= nil then check.type(c[key], "boolean", key) end
    end
    local costs = {}
    if c.cost ~= nil then
        for name, n in pairs(check.type(c.cost, "table", "skill.cost")) do
            assert(fields[name], "unknown skill cost")
            if check.number(n, name, 0) > 0 then costs[name] = n end
        end
    end
    c.cost = costs
end

local function writable(self)
    return not self.detached and self.adapter.ctx:need("TheWorld").ismastersim and self.inst:IsValid()
end

function Controller:remaining(id)
    local deadline = self.deadlines[id]
    return deadline and math.max(0, deadline - self.now()) or 0
end

function Controller:reset(id)
    if not writable(self) or not self.adapter.definitions[id] or self.busy[id] then return false end
    self.deadlines[id] = nil
    return true
end

function Controller:set_enabled(id, enabled)
    if not writable(self) or not self.adapter.definitions[id] then return false end
    self.enabled[id] = check.type(enabled, "boolean", "enabled")
    return true
end

local function live(self)
    local inst = self.inst
    if not writable(self) or inst.is_teleporting then return false end
    local health = inst.components.health
    return not inst:HasTag("playerghost") and not (health and health:IsDead())
end

local function affordable(inst, name, amount)
    local component = inst.components[name]
    if not component or component.redirect or component.ignore then return false end
    local value = component[fields[name]]
    if name == "health" then return value > amount and not component:IsInvincible() end
    return value >= amount
end

local function eligible(self, c, data, passive)
    if (c.event ~= nil) ~= passive then return false, "passive" end
    if not self.enabled[c.id] then return false, "disabled" end
    if not live(self) then return false, "inactive" end
    if self:remaining(c.id) > 0 then return false, "cooldown" end
    if c.can_cast then
        local allowed, reason = c.can_cast(self.inst, data)
        if not allowed then return false, reason or "denied" end
    end
    for _, name in ipairs(resources) do
        if c.cost[name] and not affordable(self.inst, name, c.cost[name]) then return false, name end
    end
    return true
end

local function pay(inst, name, amount, id)
    local component = inst.components[name]
    local before = component[fields[name]]
    if name == "health" then
        component:DoDelta(-amount, false, id, false, nil, true)
    elseif name == "hunger" then
        component:DoDelta(-amount, false, true)
    else
        component:DoDelta(-amount, false)
    end
    -- 原生组件和其他模组可能截断、转移或取消扣费。未足额扣费时禁止释放。
    return before - component[fields[name]] >= amount - 1e-8
end

local function attempt(self, c, data, passive, preview)
    local ok, reason = eligible(self, c, data, passive)
    if not ok or preview then return ok, reason end
    self.paying = true
    for _, name in ipairs(resources) do
        local amount = c.cost[name]
        if amount then
            if not live(self) then return false, "inactive" end
            if not affordable(self.inst, name, amount) or not pay(self.inst, name, amount, c.id) then
                return false, name
            end
        end
    end
    self.paying = false
    if not live(self) then return false, "inactive" end
    if c.cooldown > 0 then self.deadlines[c.id] = self.now() + c.cooldown end
    c.cast(self.inst, data)
    return true
end

-- 同技能递归、扣费产生的事件均不允许再次扣费。技能实际命中可触发其他被动。
local function run(self, id, data, passive, preview)
    local c = self.adapter.definitions[id]
    if not c then return false, "unknown" end
    if self.detached then return false, "inactive" end
    if self.busy[id] or self.paying then return false, "busy" end
    self.busy[id] = true
    local ok, result, reason = pcall(attempt, self, c, data, passive, preview)
    self.busy[id], self.paying = nil, false
    if not ok then error(result, 0) end
    return result, reason
end

function Controller:can_cast(id, data)
    return run(self, id, data, false, true)
end

function Controller:cast(id, data)
    return run(self, id, data, false, false)
end

function Controller:save()
    local data = {}
    for id, c in pairs(self.adapter.definitions) do
        if c.persist ~= false then
            local left = self:remaining(id)
            if left > 0 or self.enabled[id] ~= (c.enabled ~= false) then
                data[id] = { remaining = left, enabled = self.enabled[id] }
            end
        end
    end
    return data
end

function Controller:prepare_load(data)
    if not writable(self) or next(self.busy) then return false end
    check.type(data, "table", "skill save")
    local deadlines, enabled, now = {}, {}, self.now()
    for id, c in pairs(self.adapter.definitions) do
        enabled[id] = c.enabled ~= false
        if c.persist ~= false and data[id] ~= nil then
            local entry = check.type(data[id], "table", id)
            local left = check.number(entry.remaining, "remaining", 0)
            if left > 0 then deadlines[id] = now + math.min(c.cooldown, left) end
            if entry.enabled ~= nil then enabled[id] = check.type(entry.enabled, "boolean", "enabled") end
        end
    end
    return { set = { deadlines = deadlines, enabled = enabled } }
end

Controller.load = require("mdst.persistence_group").load

function Controller:detach()
    if self.detached then return end
    self.detached = true
    self.inst:RemoveEventCallback("onremove", self.on_remove)
    for id, fn in pairs(self.listeners) do
        self.inst:RemoveEventCallback(self.adapter.definitions[id].event, fn)
    end
    self.listeners, self.deadlines, self.enabled = {}, {}, {}
    self.adapter.controllers[self.inst] = nil
end

function Skill.adapter()
    local adapter = { definitions = {}, order = {}, controllers = setmetatable({}, { __mode = "kv" }) }
    function adapter.prepare(ctx, c)
        validate(c)
        ctx:claim("skill", c.id)
        local now = ctx:api("GetTime")
        return function()
            adapter.ctx, adapter.now = ctx, now
            adapter.definitions[c.id] = c
            adapter.order[#adapter.order + 1] = c
        end
    end
    function adapter:attach(inst)
        assert(self.ctx, "register skill definitions before attach")
        if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        if self.controllers[inst] then return self.controllers[inst] end
        local ctl = setmetatable({
            inst = inst, adapter = self, now = self.now, listeners = {}, busy = {}, enabled = {}, deadlines = {},
        }, Controller)
        self.controllers[inst] = ctl
        ctl.on_remove = function() ctl:detach() end
        inst:ListenForEvent("onremove", ctl.on_remove)
        for _, c in ipairs(self.order) do
            local id = c.id
            ctl.enabled[id] = c.enabled ~= false
            if c.event then
                local fn = function(_, data) run(ctl, id, data, true, false) end
                ctl.listeners[id] = fn
                inst:ListenForEvent(c.event, fn)
            end
        end
        return ctl
    end
    adapter.methods = methods
    return adapter
end

return Skill
