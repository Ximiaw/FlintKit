-- 每个应用持有一套状态定义。一个实体的每种状态共享层数、期限和周期任务。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id max_stacks policy kind duration interval can_apply on_change on_tick "
        .. "dispellable persist remove_on_death"
)
local Buff = {}
local Controller = {}
Controller.__index = Controller

local policies = { refresh = true, extend = true, keep = true, replace = true, ignore = true }

local function writable(self)
    return not self.detached and self.adapter.ctx:need("TheWorld").ismastersim and self.inst:IsValid()
end

local function count(n)
    if n == nil then return 1 end
    check.number(n, "stacks", 1)
    assert(n % 1 == 0, "stacks must be an integer")
    return n
end

local function validate(c)
    check.id(c.id, "buff.id")
    c.max_stacks = count(c.max_stacks)
    if c.policy == nil then c.policy = "refresh" end
    assert(policies[c.policy], "unknown buff.policy")
    if c.kind == nil then c.kind = "buff" end
    assert(c.kind == "buff" or c.kind == "debuff", "unknown buff.kind")
    for _, key in ipairs({ "duration", "interval" }) do
        if c[key] ~= nil then assert(check.number(c[key], key) > 0, key .. " must be positive") end
    end
    for _, key in ipairs({ "can_apply", "on_change", "on_tick" }) do
        if c[key] ~= nil then check.type(c[key], "function", key) end
    end
    assert((c.interval == nil) == (c.on_tick == nil), "interval and on_tick must be set together")
    for _, key in ipairs({ "dispellable", "persist", "remove_on_death" }) do
        if c[key] ~= nil then check.type(c[key], "boolean", key) end
    end
end

local function source(entry)
    local inst = entry.source
    if inst and inst:IsValid() then return inst end
end

local function notify(self, c, entry, old, reason)
    if c.on_change then c.on_change(self.inst, entry.stacks, old, reason, source(entry)) end
end

local function cancel(entry)
    if entry.task then
        entry.task:Cancel()
        entry.task = nil
    end
end

local function remove(self, c, reason, amount)
    local entry = self.active[c.id]
    if not entry then return false end
    local old = entry.stacks
    entry.stacks = math.max(0, old - (amount or old))
    if entry.stacks == 0 then
        self.active[c.id] = nil
        cancel(entry)
    end
    notify(self, c, entry, old, reason)
    return true
end

-- 只为最近的到期或周期安排一次唤醒。若同帧相遇，优先到期。跳过延迟帧错过的周期。
local function schedule(self, c, entry)
    local wake = math.min(entry.expires or math.huge, entry.tick or math.huge)
    if wake == math.huge then return end
    local task
    task = self.inst:DoTaskInTime(math.max(0, wake - self.now()), function()
        if entry.task ~= task or self.active[c.id] ~= entry then return end
        entry.task = nil
        local now = self.now()
        if entry.expires and now >= entry.expires then
            remove(self, c, "expire")
        elseif entry.tick and now >= entry.tick then
            entry.tick = now + c.interval
            schedule(self, c, entry)
            c.on_tick(self.inst, entry.stacks, source(entry))
        else
            schedule(self, c, entry)
        end
    end)
    entry.task = task
end

function Controller:stacks(id)
    local entry = self.active[id]
    return entry and entry.stacks or 0
end

function Controller:remaining(id)
    local entry = self.active[id]
    if not entry then return 0 end
    return entry.expires and math.max(0, entry.expires - self.now()) or math.huge
end

function Controller:apply(id, from, amount)
    if not writable(self) or self.loading then return false, "inactive" end
    local c = self.adapter.definitions[id]
    if not c then return false, "unknown" end
    amount = count(amount)
    if from and not from:IsValid() then return false, "source" end
    if self.active[id] and c.policy == "ignore" then return false, "active" end
    if c.can_apply then
        local ok, reason = c.can_apply(self.inst, from, amount)
        if not ok then return false, reason or "denied" end
        if not writable(self) then return false, "inactive" end
    end
    local entry = self.active[id] or { stacks = 0 }
    local old, now = entry.stacks, self.now()
    cancel(entry)
    entry.source = from
    entry.stacks = math.min(c.max_stacks, (c.policy == "replace" and 0 or old) + amount)
    if c.duration then
        if old == 0 or c.policy == "refresh" or c.policy == "replace" then
            entry.expires = now + c.duration
        elseif c.policy == "extend" then
            entry.expires = entry.expires + c.duration
        end
    end
    if c.interval and (old == 0 or c.policy == "replace") then entry.tick = now + c.interval end
    self.active[id] = entry
    schedule(self, c, entry)
    notify(self, c, entry, old, old == 0 and "apply" or c.policy)
    return true, entry.stacks
end

function Controller:remove(id, amount)
    local c = self.adapter.definitions[id]
    if not c or self.loading or not writable(self) then return false end
    return remove(self, c, "remove", amount ~= nil and count(amount) or nil)
end

function Controller:dispel(kind)
    assert(kind == nil or kind == "buff" or kind == "debuff", "unknown buff.kind")
    if self.loading or not writable(self) then return 0 end
    local n = 0
    for _, c in ipairs(self.adapter.order) do
        if (not kind or c.kind == kind) and c.dispellable ~= false and remove(self, c, "dispel") then n = n + 1 end
    end
    return n
end

function Controller:save()
    local data, now = {}, self.now()
    for id, entry in pairs(self.active) do
        if self.adapter.definitions[id].persist ~= false and (not entry.expires or entry.expires > now) then
            data[id] = {
                stacks = entry.stacks,
                remaining = entry.expires and entry.expires - now,
                tick = entry.tick and math.max(0, entry.tick - now),
            }
        end
    end
    return data
end

local function restore(self, previous)
    -- 先切换所有计时器，再通知效果。业务回调失败也不能让旧任务影响新状态。
    for _, entry in pairs(previous) do cancel(entry) end
    for _, c in ipairs(self.adapter.order) do
        local entry = self.active[c.id]
        if entry then schedule(self, c, entry) end
    end
    for _, c in ipairs(self.adapter.order) do
        if self.detached then return end
        local old = previous[c.id]
        if old then
            notify(self, c, { stacks = 0, source = old.source }, old.stacks, "clear")
        end
        local entry = self.active[c.id]
        if entry and not self.detached then notify(self, c, entry, 0, "load") end
    end
end

function Controller:prepare_load(data)
    if not writable(self) or self.loading then return false end
    check.type(data, "table", "buff save")
    local now, entries = self.now(), {}
    for id, saved in pairs(data) do
        local c = self.adapter.definitions[id]
        if c and c.persist ~= false then
            check.type(saved, "table", id)
            local entry = { stacks = math.min(c.max_stacks, count(assert(saved.stacks, "missing stacks"))) }
            if c.duration then
                local left = saved.remaining
                if left == nil then left = c.duration end
                entry.expires = now + check.number(left, "remaining", 0)
            end
            if c.interval then
                local tick = saved.tick
                if tick == nil then tick = c.interval end
                entry.tick = now + math.min(c.interval, check.number(tick, "tick", 0))
            end
            if not entry.expires or entry.expires > now then entries[id] = entry end
        end
    end
    local previous = self.active
    return {
        set = { active = entries, loading = true },
        notify = function()
            local ok, message = pcall(restore, self, previous)
            self.loading = nil
            if not ok then error(message, 0) end
        end,
    }
end

Controller.load = require("mdst.persistence_group").load

function Controller:detach()
    if self.detached then return end
    self.detached = true
    self.inst:RemoveEventCallback("death", self.on_death)
    self.inst:RemoveEventCallback("onremove", self.on_remove)
    for _, c in ipairs(self.adapter.order) do remove(self, c, "detach") end
    self.adapter.controllers[self.inst] = nil
end

function Buff.adapter()
    local adapter = { definitions = {}, order = {}, controllers = setmetatable({}, { __mode = "kv" }) }
    function adapter.prepare(ctx, c)
        validate(c)
        ctx:claim("buff", c.id)
        local now = ctx:api("GetTime")
        return function()
            adapter.ctx, adapter.now = ctx, now
            adapter.definitions[c.id] = c
            adapter.order[#adapter.order + 1] = c
        end
    end
    function adapter:attach(inst)
        assert(self.ctx, "register buff definitions before attach")
        if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        if self.controllers[inst] then return self.controllers[inst] end
        local ctl = setmetatable({ inst = inst, adapter = self, active = {}, now = self.now }, Controller)
        ctl.on_remove = function() ctl:detach() end
        ctl.on_death = function()
            for _, c in ipairs(self.order) do
                if c.remove_on_death then remove(ctl, c, "death") end
            end
        end
        self.controllers[inst] = ctl
        inst:ListenForEvent("death", ctl.on_death)
        inst:ListenForEvent("onremove", ctl.on_remove)
        return ctl
    end
    adapter.methods = methods
    return adapter
end

return Buff
