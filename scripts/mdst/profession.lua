-- 一个职业方案共享升级曲线。转职保留等级及未用经验，属性和技能由当前职业重新推导。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id start xp roles on_change",
    { level = "xp" },
    { role = "roles" }
)
local Profession = {}
local Career = {}
Career.__index = Career

local function integer(n, label, low, high)
    check.number(n, label, low, high)
    assert(n % 1 == 0, label .. " must be an integer")
    return n
end

local function optional(t, label)
    if t == nil then return {} end
    return check.type(t, "table", label)
end

local function stat_map(t)
    local out = {}
    for key, n in pairs(optional(t, "stats")) do out[check.id(key, "stat")] = check.number(n, key) end
    return out
end

local function attributes(role, level)
    local stats = stat_map(role.base)
    for key, per_level in pairs(role.growth) do
        stats[key] = check.number((stats[key] or 0) + per_level * (level - 1), key)
    end
    return stats
end

local function prepare(ctx, c)
    ctx:claim("profession", check.id(c.id, "profession.id"))
    local schema = { ctx = ctx, start = check.id(c.start, "start"), roles = {}, xp = {}, skills = {} }
    if c.on_change ~= nil then schema.on_change = check.type(c.on_change, "function", "on_change") end
    for i, cost in ipairs(check.list(c.xp, "xp")) do schema.xp[i] = integer(cost, "xp cost", 1) end
    local cap = #schema.xp + 1
    for name, value in pairs(check.type(c.roles, "table", "roles")) do
        check.id(name, "role")
        check.type(value, "table", name)
        local role = { base = stat_map(value.base), growth = stat_map(value.growth), skills = {}, branches = {} }
        attributes(role, cap)
        for skill, level in pairs(optional(value.skills, "skills")) do
            check.id(skill, "skill")
            role.skills[skill] = integer(level, "skill level", 1, cap)
            schema.skills[skill] = true
        end
        for target, edge in pairs(optional(value.branches, "branches")) do
            assert(c.roles[target] and target ~= name, "invalid branch")
            check.type(edge, "table", "branch")
            local branch = { level = integer(edge.level, "branch level", 1, cap) }
            if edge.skill ~= nil then
                assert(role.skills[edge.skill], "unknown required skill")
                branch.skill = edge.skill
            end
            if edge.condition ~= nil then branch.condition = check.type(edge.condition, "function", "condition") end
            role.branches[target] = branch
        end
        schema.roles[name] = role
    end
    assert(schema.roles[c.start], "unknown starting role")
    -- 计算静态可达的最低等级。动态条件只在转职时调用，读档不能再次消费或重做任务。
    local min = { [c.start] = 1 }
    local changed = true
    while changed do
        changed = false
        for name, role in pairs(schema.roles) do
            if min[name] then
                for target, branch in pairs(role.branches) do
                    local need = math.max(min[name], branch.level, role.skills[branch.skill] or 1)
                    if not min[target] or min[target] > need then
                        min[target] = need
                        changed = true
                    end
                end
            end
        end
    end
    for name, role in pairs(schema.roles) do role.minimum = assert(min[name], "unreachable role " .. name) end
    return schema
end

local function writable(self)
    return not self.closed and not self.busy and self.schema.ctx:need("TheWorld").ismastersim and self.inst:IsValid()
end

local function notify(self, reason, old)
    if self.schema.on_change then self.schema.on_change(self.inst, self, reason, old) end
end

function Career:progress()
    return { role = self.role, level = self.level, xp = self.xp, needed = self.schema.xp[self.level] }
end

function Career:stats()
    if self.closed then return {} end
    return attributes(self.schema.roles[self.role], self.level)
end

function Career:has_skill(name)
    local level = self.schema.roles[self.role].skills[name]
    return not self.closed and level ~= nil and self.level >= level
end

-- 只管理本职业方案声明的技能，保留其他系统的授予和冷却。
function Career:sync_skills(controller)
    if not self.schema.ctx:need("TheWorld").ismastersim then return false, "client" end
    for name in pairs(self.schema.skills) do
        if not controller:set_enabled(name, self:has_skill(name)) then return false, name end
    end
    return true
end

function Career:gain(amount)
    if not writable(self) then return false, "inactive" end
    integer(amount, "xp", 1)
    if not self.schema.xp[self.level] then return false, "max_level" end
    local old = self:progress()
    local xp, level = check.number(self.xp + amount, "xp"), self.level
    while self.schema.xp[level] and xp >= self.schema.xp[level] do
        xp = xp - self.schema.xp[level]
        level = level + 1
    end
    self.xp = self.schema.xp[level] and xp or 0
    self.level = level
    notify(self, level == old.level and "gain" or "level", old)
    return true, level - old.level
end

function Career:can_promote(target)
    if not writable(self) then return false, "inactive" end
    local branch = self.schema.roles[self.role].branches[target]
    if not branch then return false, "branch" end
    if self.level < branch.level then return false, "level" end
    if branch.skill and not self:has_skill(branch.skill) then return false, "skill" end
    if branch.condition then
        self.busy = true
        local ok, allowed, reason = pcall(branch.condition, self.inst, self, target)
        self.busy = false
        if not ok then error(allowed, 0) end
        if not allowed then return false, reason or "denied" end
        if not writable(self) then return false, "inactive" end
    end
    return true
end

function Career:promote(target)
    local ok, reason = self:can_promote(target)
    if not ok then return false, reason end
    local old = self:progress()
    self.role = target
    notify(self, "promote", old)
    return true
end

function Career:save()
    return { role = self.role, level = self.level, xp = self.xp }
end

function Career:prepare_load(data)
    if not writable(self) then return false, "inactive" end
    check.type(data, "table", "profession save")
    local role = assert(self.schema.roles[data.role], "unknown saved role")
    local level = integer(data.level, "level", role.minimum, #self.schema.xp + 1)
    local xp = integer(data.xp, "xp", 0, (self.schema.xp[level] or 1) - 1)
    local old = self:progress()
    return {
        set = { role = data.role, level = level, xp = xp },
        notify = function() notify(self, "load", old) end,
    }
end

Career.load = require("mdst.persistence_group").load

function Career:detach()
    if self.closed then return end
    self.closed = true
    self.schema.bindings[self.inst] = nil
    self.inst:RemoveEventCallback("onremove", self.remove)
    notify(self, "detach", self:progress())
end

function Profession.adapter()
    local definitions, adapter = {}, {}
    function adapter.prepare(ctx, c)
        local schema = prepare(ctx, c)
        return function()
            schema.bindings = setmetatable({}, { __mode = "kv" })
            definitions[c.id] = schema
        end
    end
    function adapter.attach(_, inst, id)
        local schema = assert(definitions[id], "unknown profession schema")
        if not schema.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        if schema.bindings[inst] then return schema.bindings[inst] end
        local self = setmetatable({ inst = inst, schema = schema, role = schema.start, level = 1, xp = 0 }, Career)
        schema.bindings[inst] = self
        self.remove = function() self:detach() end
        inst:ListenForEvent("onremove", self.remove)
        notify(self, "attach")
        return self
    end
    adapter.methods = methods
    return adapter
end

return Profession
