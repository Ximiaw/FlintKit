-- 把 DST 监听和任务交给同一实体管理，离场或显式解绑时统一取消。
local check = require("mdst.check")
local methods = require("mdst.methods")("id side listeners timers", { listener = "listeners", timer = "timers" })
local Event, Group = {}, {}
Group.__index = Group

local function listener(spec)
    check.type(spec, "table", "listener")
    check.string(spec.event, "listener.event")
    assert(spec.event ~= "onremove", "onremove is reserved for cleanup")
    check.type(spec.fn, "function", "listener.fn")
    if spec.once ~= nil then check.type(spec.once, "boolean", "listener.once") end
    if spec.source ~= nil then check.type(spec.source, "function", "listener.source") end
    if spec.guard ~= nil then check.type(spec.guard, "function", "listener.guard") end
end

local function timer(spec)
    check.type(spec, "table", "timer")
    check.type(spec.fn, "function", "timer.fn")
    if spec.delay ~= nil then check.number(spec.delay, "timer.delay", 0) end
    if spec.interval ~= nil then
        assert(check.number(spec.interval, "timer.interval") > 0, "timer.interval must be positive")
    else
        assert(spec.delay ~= nil and spec.count == nil, "one-shot timer needs delay and no count")
    end
    if spec.count ~= nil then
        assert(check.number(spec.count, "timer.count", 1) % 1 == 0, "timer.count must be integral")
    end
end

local function live(self)
    return not self.closed and self.inst:IsValid()
end

local function track(self, release)
    local function cancel()
        if not self.pending[cancel] then return false end
        self.pending[cancel] = nil
        release()
        return true
    end
    self.pending[cancel] = true
    return cancel
end

function Group:listen(spec)
    if not live(self) then return nil, "inactive" end
    listener(spec)
    local inst, source = self.inst, self.inst
    if spec.source then source = spec.source(inst) end
    if not source or not source:IsValid() then return nil, "source" end
    local cancel
    local function call(from, data)
        if not live(self) or not self.pending[cancel] then return end
        if spec.guard and not spec.guard(inst, data, from, self) then return end
        if not self.pending[cancel] then return end
        if spec.once then cancel() end
        spec.fn(inst, data, from, self)
    end
    cancel = track(self, function()
        inst:RemoveEventCallback(spec.event, call, source)
        if source ~= inst then inst:RemoveEventCallback("onremove", cancel, source) end
    end)
    inst:ListenForEvent(spec.event, call, source)
    if source ~= inst then inst:ListenForEvent("onremove", cancel, source) end
    return cancel
end

function Group:timer(spec)
    if not live(self) then return nil, "inactive" end
    timer(spec)
    local task, cancel
    local n = 0
    local function call()
        if not live(self) or not self.pending[cancel] then return end
        n = n + 1
        if not spec.interval or n == spec.count then cancel() end
        spec.fn(self.inst, n, self)
    end
    if spec.interval then
        task = self.inst:DoPeriodicTask(spec.interval, call, spec.delay or spec.interval)
    else
        task = self.inst:DoTaskInTime(spec.delay, call)
    end
    cancel = track(self, function() task:Cancel() end)
    return cancel
end

function Group:emit(event, data)
    if not live(self) then return false end
    assert(check.string(event, "event") ~= "onremove", "onremove is reserved for cleanup")
    self.inst:PushEvent(event, data)
    return true
end

function Group:detach()
    if self.closed then return false end
    self.closed = true
    self.adapter.instances[self.id][self.inst] = nil
    self.inst:RemoveEventCallback("onremove", self.on_remove)
    for cancel in pairs(self.pending) do cancel() end
    return true
end

local function bind(group, c)
    group.inst:ListenForEvent("onremove", group.on_remove)
    for _, spec in ipairs(c.listeners) do assert(group:listen(spec)) end
    for _, spec in ipairs(c.timers) do assert(group:timer(spec)) end
end

function Event.adapter()
    local adapter = { methods = methods, definitions = {}, instances = {} }
    function adapter.prepare(ctx, c)
        ctx:claim("event", check.id(c.id, "event.id"))
        if c.side == nil then c.side = "master" end
        assert(c.side == "master" or c.side == "client" or c.side == "both", "unknown event.side")
        if c.listeners == nil then c.listeners = {} end
        if c.timers == nil then c.timers = {} end
        for _, spec in ipairs(check.list(c.listeners, "listeners")) do listener(spec) end
        for _, spec in ipairs(check.list(c.timers, "timers")) do timer(spec) end
        return function()
            adapter.ctx, adapter.definitions[c.id] = ctx, c
            adapter.instances[c.id] = setmetatable({}, { __mode = "kv" })
        end
    end
    function adapter:find(inst, id)
        return self.instances[id] and self.instances[id][inst]
    end
    function adapter:attach(inst, id)
        local c = assert(self.definitions[id], "unknown event")
        local side = self.ctx:need("TheWorld").ismastersim and "master" or "client"
        if c.side ~= "both" and c.side ~= side then return nil, "side" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        local existing = self:find(inst, id)
        if existing then return existing end
        local group = setmetatable({ adapter = self, id = id, inst = inst, pending = {} }, Group)
        group.on_remove = function() group:detach() end
        self.instances[id][inst] = group
        local ok, err = pcall(bind, group, c)
        if not ok then
            group:detach()
            error(err, 0)
        end
        return group
    end
    return adapter
end

return Event
