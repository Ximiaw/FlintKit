-- 每个任务独立绑定实体。进度、接取轮数和奖励都由主模拟端控制。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id objectives repeatable can_accept can_claim reward on_change",
    { objective = "objectives" }
)
local Quest, Journal = {}, {}
Journal.__index = Journal
local MAX = 2147483647

local function valid_number(n, min)
    return type(n) == "number" and n >= min and n <= MAX and n % 1 == 0
end

local function validate(c)
    check.id(c.id, "quest.id")
    if c.repeatable ~= nil then check.type(c.repeatable, "boolean", "repeatable") end
    for _, key in ipairs({ "can_accept", "can_claim", "reward", "on_change" }) do
        if c[key] ~= nil then check.type(c[key], "function", key) end
    end
    assert(#check.list(c.objectives, "objectives") > 0, "empty objectives")
    local goals, order, events = {}, {}, {}
    for _, spec in ipairs(c.objectives) do
        check.type(spec, "table", "objective")
        local id = check.id(spec.id, "objective.id")
        assert(not goals[id], "duplicate objective " .. id)
        local count = spec.count
        if count == nil then count = 1 end
        assert(valid_number(count, 1), "objective.count must be a positive integer")
        if spec.event ~= nil then
            check.string(spec.event, "objective.event")
            assert(spec.event ~= "onremove", "cannot use onremove as objective.event")
            if not events[spec.event] then
                events[spec.event] = {}
                order[#order + 1] = spec.event
            end
            table.insert(events[spec.event], id)
        end
        if spec.match ~= nil then
            assert(spec.event, "objective.match requires an event")
            check.type(spec.match, "function", "objective.match")
        end
        goals[id] = { count = count, match = spec.match }
    end
    c.objectives, c.events, c.order = goals, events, order
end

local function available(self)
    if self.closed or not self.ctx:need("TheWorld").ismastersim or not self.inst:IsValid() then return false end
    local inst = self.inst
    local health = inst.components and inst.components.health
    return not inst:HasTag("playerghost") and not inst:HasTag("INLIMBO") and not (health and health:IsDead())
end

local function guarded(self, fn, ...)
    if self.busy then return false, "busy" end
    if not available(self) then return false, "inactive" end
    self.busy = true
    local ok, result, reason = pcall(fn, self, ...)
    self.busy = nil
    if not ok then error(result, 0) end
    return result, reason
end

local function notify(self, action)
    if self.config.on_change then self.config.on_change(self.inst, action, self) end
    return true
end

local function permitted(self, fn)
    if fn then
        local ok, reason = fn(self.inst, self)
        if not ok then return false, reason or "denied" end
        if not available(self) then return false, "inactive" end
    end
    return true
end

function Journal:completed()
    return self.rounds
end

function Journal:progress(id)
    local goal = self.config.objectives[id]
    if not goal then return nil, "unknown" end
    return self.counts[id] or 0, goal.count
end

function Journal:state()
    if not self.active then
        if self.rounds == MAX or (self.rounds > 0 and not self.config.repeatable) then return "done" end
        return "open"
    end
    for id, goal in pairs(self.config.objectives) do
        if (self.counts[id] or 0) < goal.count then return "active" end
    end
    return "ready"
end

local function accept(self)
    if self:state() ~= "open" then return false, "unavailable" end
    local ok, reason = permitted(self, self.config.can_accept)
    if not ok then return false, reason end
    self.active = true
    return notify(self, "accept")
end

local function abandon(self)
    if not self.active then return false, "not_active" end
    self.active, self.counts = false, {}
    return notify(self, "abandon")
end

local function claim(self)
    if self:state() ~= "ready" then return false, "not_ready" end
    local ok, reason = permitted(self, self.config.can_claim)
    if not ok then return false, reason end
    -- 奖励可能引发其他事件。先结清本轮，即使回调抛错也不允许重领。
    self.active, self.counts, self.rounds = false, {}, self.rounds + 1
    if self.config.reward then self.config.reward(self.inst, self.rounds, self) end
    return notify(self, "claim")
end

local function increase(self, id, amount)
    local goal = self.config.objectives[id]
    if not goal then return false, "unknown" end
    if not self.active then return false, "not_active" end
    if amount == nil then amount = 1 end
    if not valid_number(amount, 1) then return false, "amount" end
    local old = self.counts[id] or 0
    if old >= goal.count then return false, "full" end
    self.counts[id] = math.min(goal.count, old + amount)
    return notify(self, self:state() == "ready" and "ready" or "progress")
end

local function event(self, ids, data)
    if not self.active then return end
    -- 同一事件可能命中多个目标，先验证全部增量，再发一次进度通知。
    local pending = {}
    for _, id in ipairs(ids) do
        local goal, old = self.config.objectives[id], self.counts[id] or 0
        if old < goal.count then
            local amount = true
            if goal.match then amount = goal.match(self.inst, data) end
            if amount == true then amount = 1 end
            if amount then
                assert(valid_number(amount, 1), "objective.match must return a positive count, true, false or nil")
                pending[id] = math.min(old + amount, goal.count)
            end
        end
    end
    if not next(pending) or not available(self) then return end
    for id, n in pairs(pending) do self.counts[id] = n end
    return notify(self, self:state() == "ready" and "ready" or "progress")
end

function Journal:accept() return guarded(self, accept) end
function Journal:abandon() return guarded(self, abandon) end
function Journal:claim() return guarded(self, claim) end
function Journal:advance(id, amount) return guarded(self, increase, id, amount) end

function Journal:save()
    local counts = {}
    for id, n in pairs(self.counts) do counts[id] = n end
    return { active = self.active, completed = self.rounds, counts = counts }
end

function Journal:prepare_load(data)
    if self.closed or self.busy or not self.ctx:need("TheWorld").ismastersim then return false end
    check.type(data, "table", "quest save")
    check.type(data.active, "boolean", "active")
    local rounds = data.completed
    assert(valid_number(rounds, 0), "invalid completed count")
    local limit = self.config.repeatable and MAX or 1
    assert(rounds <= limit and (not data.active or rounds < limit), "quest already complete")
    local counts = {}
    for id, n in pairs(check.type(data.counts, "table", "counts")) do
        local goal = self.config.objectives[id]
        assert(data.active and goal and valid_number(n, 0) and n <= goal.count, "invalid objective progress")
        counts[id] = n
    end
    return { set = { counts = counts, active = data.active, rounds = rounds } }
end

Journal.load = require("mdst.persistence_group").load

function Journal:detach()
    if self.closed then return false end
    self.closed = true
    for name, fn in pairs(self.listeners) do self.inst:RemoveEventCallback(name, fn) end
    self.config.controllers[self.inst] = nil
    self.listeners = {}
    return true
end

function Quest.adapter()
    local adapter = { definitions = {} }
    function adapter.prepare(ctx, c)
        validate(c)
        ctx:claim("quest", c.id)
        return function()
            c.controllers = setmetatable({}, { __mode = "kv" })
            adapter.ctx, adapter.definitions[c.id] = ctx, c
        end
    end
    function adapter:attach(inst, id)
        local c = assert(self.definitions[id], "unknown quest " .. tostring(id))
        if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        if c.controllers[inst] then return c.controllers[inst] end
        local ctl = setmetatable({
            ctx = self.ctx, config = c, inst = inst, listeners = {}, counts = {}, active = false, rounds = 0,
        }, Journal)
        c.controllers[inst] = ctl
        ctl.listeners.onremove = function() ctl:detach() end
        inst:ListenForEvent("onremove", ctl.listeners.onremove)
        for _, name in ipairs(c.order) do
            local ids = c.events[name]
            ctl.listeners[name] = function(_, data) guarded(ctl, event, ids, data) end
            inst:ListenForEvent(name, ctl.listeners[name])
        end
        return ctl
    end
    adapter.methods = methods
    return adapter
end

return Quest
