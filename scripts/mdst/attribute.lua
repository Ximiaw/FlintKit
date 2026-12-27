-- 来源按固定顺序求和、相乘，再做一次截断。每次都从基础值计算，避免卸下时反算。
local check = require("mdst.check")
local group = require("mdst.persistence_group")
local methods = require("mdst.methods")("id base min max on_change")
local Attribute, Value = {}, {}
Value.__index = Value

local function calculate(c, base, mods)
    local keys = {}
    for key in pairs(mods) do keys[#keys + 1] = key end
    table.sort(keys)
    local result = base
    for _, key in ipairs(keys) do result = result + mods[key].add end
    for _, key in ipairs(keys) do result = result * mods[key].mult end
    check.number(result, "attribute result")
    if c.min then result = math.max(c.min, result) end
    if c.max then result = math.min(c.max, result) end
    return result
end

local function candidate(self, data)
    if self.closed or not self.inst:IsValid() then return false, "inactive" end
    if not self.adapter.ctx:need("TheWorld").ismastersim then return false, "client" end
    if self.busy then return false, "busy" end
    local old, c = self.value, self.config
    local value = calculate(c, data.base, data.mods)
    local plan = { set = { value = value, data = data } }
    if c.on_change and value ~= old then
        plan.notify = function()
            if self.closed or self.data ~= data then return end
            self.busy = true
            local ok, err = pcall(c.on_change, self.inst, value, old, self)
            self.busy = nil
            if not ok then error(err, 0) end
        end
    end
    return plan, value
end

local function update(self, data)
    return group.commit(self, candidate(self, data))
end

local function modifier(spec)
    check.type(spec, "table", "modifier")
    local add, mult = spec.add, spec.mult
    assert(add ~= nil or mult ~= nil, "modifier needs add or mult")
    return {
        add = add == nil and 0 or check.number(add, "add"),
        mult = mult == nil and 1 or check.number(mult, "mult", 0),
    }
end

function Value:get()
    assert(not self.closed, "inactive attribute")
    return self.value
end

function Value:save()
    local mods = {}
    for key, spec in pairs(self.data.mods) do mods[key] = modifier(spec) end
    return { base = self.data.base, mods = mods }
end

function Value:prepare_load(data)
    check.type(data, "table", "attribute data")
    local mods = {}
    for key, spec in pairs(check.type(data.mods, "table", "mods")) do
        mods[check.string(key, "source")] = modifier(spec)
    end
    return candidate(self, { base = check.number(data.base, "base"), mods = mods })
end

Value.load = group.load

function Value:set_base(base)
    return update(self, { base = check.number(base, "base"), mods = self.data.mods })
end

function Value:set(source, spec)
    local data = self:save()
    data.mods[check.string(source, "source")] = modifier(spec)
    return update(self, data)
end

function Value:remove(source)
    if not self.data.mods[check.string(source, "source")] then return false, "missing" end
    local data = self:save()
    data.mods[source] = nil
    return update(self, data)
end

function Value:clear()
    return update(self, { base = self.data.base, mods = {} })
end

function Value:detach()
    if self.closed then return false end
    self.closed = true
    self.inst:RemoveEventCallback("onremove", self.on_remove)
    self.adapter.instances[self.config.id][self.inst] = nil
    return true
end

function Attribute.adapter()
    local adapter = { definitions = {}, instances = {}, methods = methods }
    function adapter.prepare(ctx, c)
        ctx:claim("attribute", check.id(c.id, "attribute.id"))
        check.number(c.base, "attribute.base")
        if c.min ~= nil then check.number(c.min, "attribute.min") end
        if c.max ~= nil then check.number(c.max, "attribute.max", c.min) end
        if c.on_change ~= nil then check.type(c.on_change, "function", "attribute.on_change") end
        return function()
            adapter.ctx, adapter.definitions[c.id] = ctx, c
            adapter.instances[c.id] = setmetatable({}, { __mode = "kv" })
        end
    end
    function adapter:find(inst, id)
        return self.instances[id] and self.instances[id][inst]
    end
    function adapter:attach(inst, id)
        local c = assert(self.definitions[id], "unknown attribute")
        if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        local current = self:find(inst, id)
        if current then return current end
        local value = setmetatable({
            adapter = self, config = c, inst = inst,
            data = { base = c.base, mods = {} }, value = calculate(c, c.base, {}),
        }, Value)
        value.on_remove = function() value:detach() end
        inst:ListenForEvent("onremove", value.on_remove)
        self.instances[id][inst] = value
        return value
    end
    return adapter
end

return Attribute
