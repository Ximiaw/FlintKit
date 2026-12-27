-- Per-entity save slots. Only plain data crosses the engine's OnSave boundary.
local check = require("mdst.check")
local group = require("mdst.persistence_group")
local methods = require("mdst.methods")(
    "id version defaults migrations save load validate on_error protect_load",
    nil,
    { migration = "migrations" }
)
local Persistence, Slot = {}, {}
Slot.__index = Slot

local function integer(n, label)
    check.number(n, label, 1)
    assert(n % 1 == 0, label .. " must be an integer")
    return n
end

local function copy(value, path, active, depth)
    local kind = type(value)
    if kind == "boolean" or kind == "string" then return value end
    if kind == "number" then return check.number(value, path) end
    assert(kind == "table" and getmetatable(value) == nil, path .. " must be plain data")
    assert(depth < 64 and not active[value], path .. " contains a cycle or excessive nesting")
    active[value] = true
    local out = {}
    for k, v in pairs(value) do
        if type(k) ~= "string" then integer(k, path .. " key") end
        out[k] = copy(v, path .. "." .. k, active, depth + 1)
    end
    active[value] = nil
    return out
end

local function snapshot(t)
    return copy(check.type(t, "table", "data"), "data", {}, 0)
end

local function validate(config, data)
    data = snapshot(data)
    if config.validate then assert(config.validate(data), "invalid data for " .. config.id) end
    return data
end

-- Bindings expose a separate instance API even for slots with the same schema.
function Slot:player(userid)
    check.string(userid, "userid")
    assert(not self.blocked, "unreadable slot")
    local users = self.data.users or {}
    self.data.users = users
    users[userid] = users[userid] or {}
    return users[userid]
end

function Slot:save()
    if self.blocked then return self.original end
    local c = self.config
    local data = self.data
    if c.save then data = c.save(self.inst, data) end
    return { version = c.version, data = validate(c, data) }
end

local function decode(c, record)
    check.type(record, "table", "record")
    local version = integer(record.version, "version")
    assert(version <= c.version, "newer version for " .. c.id)
    local data = snapshot(record.data)
    while version < c.version do
        local migrate = assert(c.migrations[version], "missing migration from " .. version)
        data = snapshot(migrate(data))
        version = version + 1
    end
    return validate(c, data)
end

function Slot:load(record, newents)
    local c = self.config
    local ok, data = pcall(decode, c, record)
    if ok and c.load and c.protect_load then
        local previous = self.data
        self.blocked, self.original, self.data = nil, nil, data
        local applied, err = pcall(c.load, self.inst, data, newents)
        if not applied then
            self.data, ok, data = previous, false, tostring(err)
        end
    end
    if not ok then
        -- Older mod versions must never replace an unknown newer record with defaults.
        self.blocked, self.original = data, record
        if c.on_error then c.on_error(self.inst, data)
        else print("[mdst.persistence] " .. c.id .. ": " .. tostring(data)) end
        return false, data
    end
    self.blocked, self.original, self.data = nil, nil, data
    if c.load and not c.protect_load then c.load(self.inst, data, newents) end
    return true
end

local function pack(...)
    return { n = select("#", ...), ... }
end

local unpack_values = unpack or rawget(table, "unpack")
local function hook(inst)
    local entries = {}
    local save, load = inst.OnSave, inst.OnLoad
    inst.OnSave = function(entity, data, ...)
        local result
        if save then result = pack(save(entity, data, ...)) end
        for _, slot in ipairs(entries) do
            assert(data[slot.key] == nil, "save key collision " .. slot.key)
            data[slot.key] = slot:save()
        end
        if result then return unpack_values(result, 1, result.n) end
    end
    inst.OnLoad = function(entity, data, newents, ...)
        local result
        if load then result = pack(load(entity, data, newents, ...)) end
        for _, slot in ipairs(entries) do
            if data and data[slot.key] ~= nil then slot:load(data[slot.key], newents) end
        end
        if result then return unpack_values(result, 1, result.n) end
    end
    return entries
end

local function prepare(ctx, c)
    ctx:claim("persistence", check.id(c.id, "persistence.id"))
    if c.version == nil then c.version = 1 end
    integer(c.version, "version")
    for _, key in ipairs({ "save", "load", "validate", "on_error" }) do
        if c[key] ~= nil then check.type(c[key], "function", key) end
    end
    if c.protect_load ~= nil then check.type(c.protect_load, "boolean", "protect_load") end
    local migrations = {}
    if c.migrations ~= nil then
        for v, fn in pairs(check.type(c.migrations, "table", "migrations")) do
            assert(integer(v, "migration") < c.version, "migration outside version range")
            migrations[v] = check.type(fn, "function", "migration")
        end
    end
    c.migrations = migrations
    if c.defaults == nil then c.defaults = {} end
    c.defaults = snapshot(c.defaults)
    return c
end

function Persistence.adapter()
    local definitions, adapter = {}, {}
    local context, loading = nil, {}
    -- Weak values avoid Lua 5.1's weak-key cycles. The entity hooks own the slots.
    local bindings = setmetatable({}, { __mode = "kv" })
    function adapter.prepare(ctx, c)
        local config = prepare(ctx, c)
        return function()
            context = ctx
            definitions[c.id] = { config = config, context = ctx }
        end
    end
    function adapter.load_group(_, owner, names, data, fields)
        assert(context and context:need("TheWorld").ismastersim, "load_group requires a registered master slot")
        check.type(owner, "table", "owner")
        assert(not loading[owner], "recursive load_group")
        local saved = snapshot(data)
        loading[owner] = true
        local ok, warning = pcall(group.restore, owner, names, saved, fields)
        loading[owner] = nil
        if not ok then error(warning, 0) end
        return true, warning
    end
    function adapter.attach(_, inst, id)
        local def = assert(definitions[id], "unknown persistence slot " .. tostring(id))
        if not def.context:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        local entries = bindings[inst]
        if not entries then
            entries = hook(inst)
            bindings[inst] = entries
        end
        for _, other in ipairs(entries) do
            if other.config.id == id then return other end
        end
        local slot = setmetatable({
            inst = inst, key = "mdst_save_" .. id, config = def.config, data = snapshot(def.config.defaults),
        }, Slot)
        entries[#entries + 1] = slot
        return slot
    end
    adapter.methods = methods
    return adapter
end

return Persistence
