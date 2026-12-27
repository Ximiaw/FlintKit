-- 一份声明对应同一实体上的一组 netvar。引擎要求主客端创建顺序严格相同。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id namespace fields",
    { field = "fields" }
)
local Network, State = {}, {}
State.__index = State

-- 范围依据 DST scripts/netvars.lua。带符号类型采用引擎文档中较保守的下限。
local integers = {
    tinybyte = { 0, 7 }, smallbyte = { 0, 63 }, byte = { 0, 255 },
    shortint = { -32767, 32767 }, ushortint = { 0, 65535 },
    int = { -2147483647, 2147483647 }, uint = { 0, 4294967295 },
}
local arrays = { bytearray = 255, smallbytearray = 63, ushortarray = 65535 }
local other = { bool = true, float = true, string = true, hash = true, entity = true, event = true }

local function integer(value, label, min, max)
    check.number(value, label, min, max)
    assert(value % 1 == 0, label .. " must be an integer")
    return value
end

local function validate(field, value)
    local kind, label = field.type, field.path
    local range = integers[kind]
    if range then
        return integer(value, label, range[1], range[2])
    elseif arrays[kind] then
        local list = check.list(value, label)
        assert(#list <= 31, label .. " exceeds 31 entries")
        local result = {}
        for i, entry in ipairs(list) do result[i] = integer(entry, label, 0, arrays[kind]) end
        return result
    elseif kind == "bool" then
        return check.type(value, "boolean", label)
    elseif kind == "float" then
        return check.number(value, label, -3.402823466e38, 3.402823466e38)
    elseif kind == "string" or kind == "hash" then
        check.type(value, "string", label)
        assert(not value:find("\0", 1, true), label .. " contains NUL")
    elseif kind == "entity" then
        if value ~= nil then
            assert(type(value) == "table" and value.Network and value.IsValid and value:IsValid(),
                label .. " expects a live networked entity or nil")
            -- AddNetwork 到分配正式网络标识之间，写入这种引用会静默读回 nil。
            local id = value.Network:GetNetworkID()
            assert(type(id) == "number" and id >= 0, label .. " expects a registered network ID")
        end
    else
        error(label .. " is an event, use push")
    end
    return value
end

local function prepare(ctx, c)
    local id = check.id(c.id, "network.id")
    ctx:claim("network", id)
    local ns = c.namespace
    if ns == nil then ns = ctx:get("modname") or "mdst" end
    assert(not check.string(ns, "namespace"):find("\0", 1, true), "namespace contains NUL")
    local schema = { ctx = ctx, path = "mdst." .. ns .. "." .. id, fields = {}, by_name = {} }
    assert(#check.list(c.fields, "network.fields") > 0, "network.fields is empty")
    for i, spec in ipairs(c.fields) do
        check.type(spec, "table", "network.fields entry")
        local name = check.id(spec.name, "network.field.name")
        assert(not schema.by_name[name], "duplicate network field " .. name)
        local kind = check.id(spec.type, "network.field.type")
        assert(integers[kind] or arrays[kind] or other[kind], "unsupported netvar " .. kind)
        local path = schema.path .. "." .. name
        local field = {
            name = name, type = kind, path = path, make = ctx:api("net_" .. kind),
            dirty = kind == "event" and path or path .. ".dirty",
        }
        if spec.default ~= nil then
            assert(kind ~= "entity" and kind ~= "event", kind .. " cannot have a default")
            field.default = validate(field, spec.default)
        end
        schema.fields[i], schema.by_name[name] = field, field
    end
    return schema
end

local function lookup(self, name)
    assert(self.inst, "network state detached")
    return assert(self.schema.by_name[name], "unknown network field " .. tostring(name))
end

local function blocked(self)
    if not self.inst or not self.inst:IsValid() then return "inactive" end
    if not self.schema.ctx:need("TheWorld").ismastersim then return "not_master" end
end

local function copy(field, value)
    if not arrays[field.type] or value == nil then return value end
    local result = {}
    for i, entry in ipairs(value) do result[i] = entry end
    return result
end

function State:get(name)
    local field = lookup(self, name)
    assert(field.type ~= "event", "event has no value")
    return copy(field, self.vars[name]:value())
end

function State:snapshot()
    assert(self.inst, "network state detached")
    local result = {}
    for _, field in ipairs(self.schema.fields) do
        if field.type ~= "event" then result[field.name] = self:get(field.name) end
    end
    return result
end

function State:set(name, value)
    local reason = blocked(self)
    if reason then return false, reason end
    local field = lookup(self, name)
    self.vars[name]:set(validate(field, value))
    return true
end

-- 在本地验证全部数据后按声明顺序提交。引擎仍独立同步每个字段。
function State:update(patch)
    local reason = blocked(self)
    if reason then return false, reason end
    local pending = {}
    for name, value in pairs(check.type(patch, "table", "network patch")) do
        pending[name] = validate(lookup(self, name), value)
    end
    for _, field in ipairs(self.schema.fields) do
        local name = field.name
        if pending[name] ~= nil then self.vars[name]:set(pending[name]) end
    end
    return true
end

function State:push(name)
    local reason = blocked(self)
    if reason then return false, reason end
    assert(lookup(self, name).type == "event", "push expects an event")
    self.vars[name]:push()
    return true
end

function State:watch(name, fn, immediate)
    local field = lookup(self, name)
    check.type(fn, "function", "watch callback")
    if immediate ~= nil then check.type(immediate, "boolean", "immediate") end
    local is_event = field.type == "event"
    assert(not (is_event and immediate), "event cannot be read immediately")
    local previous
    if not is_event then previous = self:get(name) end
    local function dirty()
        -- EntityScript 分发事件时会复制回调列表，排除同轮刚取消的订阅。
        if not self.listeners[dirty] then return end
        if is_event then return fn(self.inst) end
        local old = previous
        previous = self:get(name)
        fn(self.inst, copy(field, previous), old)
    end
    local function stop()
        if not self.listeners[dirty] then return false end
        self.listeners[dirty] = nil
        self.inst:RemoveEventCallback(field.dirty, dirty)
        return true
    end
    self.listeners[dirty] = stop
    self.inst:ListenForEvent(field.dirty, dirty)
    if immediate then
        local ok, err = pcall(fn, self.inst, copy(field, previous), nil)
        if not ok then stop() error(err, 0) end
    end
    return stop
end

function State:detach()
    if not self.inst then return false end
    for _, stop in pairs(self.listeners) do stop() end
    self.inst:RemoveEventCallback("onremove", self.onremove)
    self.inst._mdst_network[self.schema.path].state = nil
    self.inst, self.vars = nil, nil
    return true
end

local function create(inst, schema)
    local vars = {}
    local server = schema.ctx:need("TheWorld").ismastersim
    for _, field in ipairs(schema.fields) do
        local var
        if field.type == "event" then
            var = field.make(inst.GUID, field.path)
        else
            var = field.make(inst.GUID, field.path, field.dirty)
            if server and field.default ~= nil then var:set(field.default) end
        end
        vars[field.name] = var
    end
    return { schema = schema, vars = vars }
end

local Adapter = {}
Adapter.__index = Adapter

function Adapter:find(inst, id)
    local schema = self.schemas[id]
    local record = schema and inst._mdst_network and inst._mdst_network[schema.path]
    if record and record.schema == schema then return record.state end
end

function Adapter:attach(inst, id)
    local schema = assert(self.schemas[id], "unknown network schema " .. tostring(id))
    assert(inst.GUID and inst.Network and inst:IsValid(), "network requires a live networked entity")
    -- netvar 与实体同寿，解绑后只可复用原句柄，重新创建会改变双方的字段布局。
    local records = inst._mdst_network or {}
    inst._mdst_network = records
    local record = records[schema.path]
    if record then
        assert(record.schema == schema, "duplicate network schema " .. schema.path)
        if record.state then return record.state end
    else
        record = create(inst, schema)
        records[schema.path] = record
    end
    local state = setmetatable({ inst = inst, schema = schema, vars = record.vars, listeners = {} }, State)
    record.state = state
    state.onremove = function() state:detach() end
    inst:ListenForEvent("onremove", state.onremove)
    return state
end

function Network.adapter()
    local adapter = setmetatable({ schemas = {} }, Adapter)
    function adapter.prepare(ctx, c)
        local schema = prepare(ctx, c)
        return function() adapter.schemas[c.id] = schema end
    end
    adapter.methods = methods
    return adapter
end

return Network
