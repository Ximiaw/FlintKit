-- 每个装备方案按穿戴者保存成长。实体背包槽与逻辑槽共用同一套属性计算。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id items sets gems affixes pay on_change",
    nil,
    { item = "items", set = "sets", gem = "gems", affix = "affixes" }
)
local Equipment = {}
local Gear = {}
Gear.__index = Gear

local function integer(n, label, low, high)
    check.number(n, label, low, high)
    assert(n % 1 == 0, label .. " must be an integer")
    return n
end

local function optional(t, fallback)
    if t == nil then return fallback end
    return t
end

local function add(out, values, multiplier)
    for name, value in pairs(check.type(values, "table", "stats")) do
        check.id(name, "stat")
        local sum = (out[name] or 0) + check.number(value, name) * (multiplier or 1)
        out[name] = check.number(sum, name)
    end
    return out
end

local function catalogue(t)
    local result = {}
    for id, values in pairs(check.type(optional(t, {}), "table", "catalogue")) do
        result[check.id(id, "modifier")] = add({}, values)
    end
    return result
end

local function prepare(ctx, c)
    ctx:claim("equipment", check.id(c.id, "equipment.id"))
    local schema = {
        ctx = ctx, items = {}, native = {}, virtual = {}, sets = {},
        gems = catalogue(c.gems), affixes = catalogue(c.affixes),
    }
    for _, key in ipairs({ "pay", "on_change" }) do
        if c[key] ~= nil then schema[key] = check.type(c[key], "function", key) end
    end
    for id, tiers in pairs(check.type(optional(c.sets, {}), "table", "sets")) do
        local bonuses = {}
        for n, stats in pairs(check.type(tiers, "table", "tiers")) do
            bonuses[integer(n, "tier", 1)] = add({}, stats)
        end
        schema.sets[check.id(id, "set")] = bonuses
    end
    assert(next(check.type(c.items, "table", "items")), "no items")
    for id, spec in pairs(c.items) do
        check.id(id, "item")
        check.type(spec, "table", "item")
        local slot = check.string(spec.slot, "slot")
        local item = {
            slot = slot, stats = add({}, optional(spec.stats, {})), growth = add({}, optional(spec.growth, {})),
            max_level = integer(optional(spec.max_level, 0), "max_level", 0),
            sockets = integer(optional(spec.sockets, 0), "sockets", 0), affixes = {},
        }
        if spec.set ~= nil then
            assert(schema.sets[spec.set], "unknown set")
            item.set = spec.set
        end
        for _, name in ipairs(check.list(optional(spec.affixes, {}), "affixes")) do
            assert(schema.affixes[name] and not item.affixes[name], "unknown or duplicate affix")
            item.default_affix = item.default_affix or name
            item.affixes[name] = true
        end
        if spec.prefab ~= nil then
            local name = check.id(spec.prefab, "prefab")
            local mapping = schema.native[slot] or {}
            assert(not mapping[name], "duplicate slot prefab")
            mapping[name] = id
            schema.native[slot] = mapping
        else
            schema.virtual[slot] = true
        end
        assert(not (schema.virtual[slot] and schema.native[slot]), "mixed native and virtual slot")
        schema.items[id] = item
    end
    return schema
end

local function fresh(schema)
    local records = {}
    for id, item in pairs(schema.items) do
        records[id] = { level = 0, gems = {}, affix = item.default_affix }
    end
    return records
end

local function writable(self)
    return not self.closed and not self.busy and self.schema.ctx:need("TheWorld").ismastersim and self.inst:IsValid()
end

local function notify(self, reason)
    if self.schema.on_change then self.schema.on_change(self.inst, self, reason) end
    return true
end

-- 原版 inventory 在发送 equip / unequip 前已经写好槽位，以实时库存为准。
local function scan(self, slots)
    local changed = false
    local inventory = self.inst.components and self.inst.components.inventory
    for slot, mapping in pairs(self.schema.native) do
        local item = inventory:GetEquippedItem(slot)
        local id = item and mapping[item.prefab] or nil
        if slots[slot] ~= id then
            slots[slot] = id
            changed = true
        end
    end
    return changed
end

function Gear:equipped(slot)
    return self.slots[slot]
end

function Gear:inspect(id)
    local record = self.records[id]
    if not record then return nil end
    local gems = {}
    for i, gem in ipairs(record.gems) do gems[i] = gem end
    return { level = record.level, gems = gems, affix = record.affix }
end

function Gear:stats()
    local stats, counts, schema = {}, {}, self.schema
    for _, id in pairs(self.slots) do
        local item, record = schema.items[id], self.records[id]
        add(stats, item.stats)
        add(stats, item.growth, record.level)
        if record.affix then add(stats, schema.affixes[record.affix]) end
        for _, gem in ipairs(record.gems) do add(stats, schema.gems[gem]) end
        if item.set then counts[item.set] = (counts[item.set] or 0) + 1 end
    end
    for id, n in pairs(counts) do
        for tier, bonus in pairs(schema.sets[id]) do
            if n >= tier then add(stats, bonus) end
        end
    end
    return stats, counts
end

function Gear:equip(id)
    if not writable(self) then return false, "inactive" end
    local item = self.schema.items[id]
    if not item then return false, "unknown" end
    if self.schema.native[item.slot] then return false, "native" end
    if self.slots[item.slot] == id then return false, "equipped" end
    self.slots[item.slot] = id
    return notify(self, "equip")
end

function Gear:unequip(slot)
    if not writable(self) then return false, "inactive" end
    if self.schema.native[slot] then return false, "native" end
    if not self.slots[slot] then return false, "empty" end
    self.slots[slot] = nil
    return notify(self, "unequip")
end

-- 用副本构造候选。只有满足装备条件且支付成功才提交，支付回调不能重入强化。
local function update(self, slot, action, value)
    if not writable(self) then return false, "inactive" end
    local id = self.slots[slot]
    if not id then return false, "empty" end
    local item, record = self.schema.items[id], self:inspect(id)
    if action == "upgrade" then
        if record.level >= item.max_level then return false, "max_level" end
        record.level = record.level + 1
        value = record.level
    elseif action == "socket" then
        if not self.schema.gems[value] then return false, "gem" end
        if #record.gems >= item.sockets then return false, "full" end
        record.gems[#record.gems + 1] = value
    elseif action == "unsocket" then
        if not record.gems[value] then return false, "index" end
        value = table.remove(record.gems, value)
    elseif action == "reforge" then
        if not item.affixes[value] or value == record.affix then return false, "affix" end
        record.affix = value
    end
    if self.schema.pay then
        self.busy = true
        local ok, paid, reason = pcall(self.schema.pay, self.inst, action, id, value)
        self.busy = false
        if not ok then error(paid, 0) end
        if not paid then return false, reason or "cost" end
    end
    self.records[id] = record
    notify(self, action)
    return true, value
end

function Gear:upgrade(slot)
    return update(self, slot, "upgrade")
end

function Gear:socket(slot, gem)
    return update(self, slot, "socket", gem)
end

function Gear:unsocket(slot, index)
    return update(self, slot, "unsocket", index)
end

function Gear:reforge(slot, affix)
    return update(self, slot, "reforge", affix)
end

function Gear:save()
    local records, slots = {}, {}
    for id in pairs(self.records) do records[id] = self:inspect(id) end
    for slot in pairs(self.schema.virtual) do slots[slot] = self.slots[slot] end
    return { records = records, slots = slots }
end

function Gear:prepare_load(data)
    if not writable(self) then return false, "inactive" end
    check.type(data, "table", "equipment save")
    local schema, slots = self.schema, {}
    local records = fresh(schema)
    for id, saved in pairs(check.type(data.records, "table", "records")) do
        local item = schema.items[id]
        if item then
            check.type(saved, "table", "record")
            local record = records[id]
            record.level = integer(saved.level, "level", 0, item.max_level)
            if saved.affix ~= nil then
                assert(item.affixes[saved.affix], "invalid affix")
                record.affix = saved.affix
            end
            assert(#check.list(saved.gems, "gems") <= item.sockets, "too many gems")
            for i, gem in ipairs(saved.gems) do
                assert(schema.gems[gem], "invalid gem")
                record.gems[i] = gem
            end
        end
    end
    for slot, id in pairs(check.type(data.slots, "table", "slots")) do
        if schema.items[id] then
            assert(schema.virtual[slot] and schema.items[id].slot == slot, "invalid slot")
            slots[slot] = id
        end
    end
    scan(self, slots)
    return {
        set = { records = records, slots = slots },
        notify = function() notify(self, "load") end,
    }
end

Gear.load = require("mdst.persistence_group").load

function Gear:detach()
    if self.closed then return end
    self.closed = true
    self.bindings[self.inst] = nil
    self.inst:RemoveEventCallback("onremove", self.remove)
    if self.sync then
        self.inst:RemoveEventCallback("equip", self.sync)
        self.inst:RemoveEventCallback("unequip", self.sync)
    end
    self.slots = {}
    notify(self, "detach")
end

function Equipment.adapter()
    local definitions, adapter = {}, {}
    function adapter.prepare(ctx, c)
        local schema = prepare(ctx, c)
        return function()
            schema.bindings = setmetatable({}, { __mode = "kv" })
            definitions[c.id] = schema
        end
    end
    function adapter.attach(_, inst, id)
        local schema = assert(definitions[id], "unknown equipment schema")
        if not schema.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        if schema.bindings[inst] then return schema.bindings[inst] end
        local self = setmetatable({
            inst = inst, schema = schema, bindings = schema.bindings, records = fresh(schema), slots = {},
        }, Gear)
        if next(schema.native) then
            if not (inst.components and inst.components.inventory) then return nil, "inventory" end
            scan(self, self.slots)
            self.sync = function()
                if not self.closed and scan(self, self.slots) then notify(self, "sync") end
            end
            inst:ListenForEvent("equip", self.sync)
            inst:ListenForEvent("unequip", self.sync)
        end
        schema.bindings[inst] = self
        self.remove = function() self:detach() end
        inst:ListenForEvent("onremove", self.remove)
        notify(self, "attach")
        return self
    end
    adapter.methods = methods
    return adapter
end

return Equipment
