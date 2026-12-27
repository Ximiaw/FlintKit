-- 每份账本只属于一个角色和一条连续的奖励序列。仅保留未交付的批次。
local check = require("mdst.check")
local Ledger = {}
Ledger.__index = Ledger

local function integer(value, min, max)
    assert(check.number(value, "reward index", min, max or 9007199254740991) % 1 == 0, "invalid reward index")
    return value
end

local function items(self, list)
    check.list(list, "reward items")
    integer(#list, 1, 256)
    local copy = {}
    for i, name in ipairs(list) do
        assert(self.allowed[name], "unexpected reward item")
        copy[i] = name
    end
    return copy
end

local function available(self)
    if self.busy then return false, "busy" end
    if not self.inventory.ctx:need("TheWorld").ismastersim then return false, "client" end
    if not self.owner:IsValid() then return false, "invalid" end
    return true
end

function Ledger:enqueue(id, list)
    local ok, reason = available(self)
    if not ok then return false, reason end
    if integer(id, 1) ~= self.last + 1 then return false, "sequence" end
    self.pending[#self.pending + 1] = { id = id, items = items(self, list), index = 1 }
    self.last = id
    return true
end

function Ledger:status(id)
    if integer(id, 1) > self.last then return "unknown" end
    if self.pending[1] and self.pending[1].id <= id then return "pending" end
    return "paid"
end

function Ledger:pending_count()
    local count = 0
    for _, entry in ipairs(self.pending) do count = count + #entry.items - entry.index + 1 end
    return count
end

-- 每次交给背包一件。事务成功后才推进游标，满包、拒收或异常时保留剩余部分。
function Ledger:retry()
    local ok, reason = available(self)
    if not ok then return false, reason end
    for _ = 1, 256 do
        local entry = self.pending[1]
        if not entry then return true end
        self.busy = true
        local done, received, why = pcall(self.inventory.give, self.inventory, self.owner, entry.items[entry.index], 1)
        self.busy = nil
        if not done then return false, "error", received end
        if not received then return false, why end
        entry.index = entry.index + 1
        if entry.index > #entry.items then table.remove(self.pending, 1) end
    end
    if #self.pending > 0 then return false, "limit" end
    return true
end

local function snapshot(self, data)
    local last, pending = integer(data.last, 0), {}
    local records = check.list(data.pending, "pending rewards")
    for i, entry in ipairs(records) do
        local id = integer(entry.id, 1)
        assert(id == last - #records + i, "invalid reward sequence")
        local list = items(self, entry.items)
        pending[i] = { id = id, items = list, index = integer(entry.index, 1, i == 1 and #list or 1) }
    end
    return { last = last, pending = pending }
end

function Ledger:save()
    return snapshot(self, self)
end

function Ledger:prepare_load(data)
    local ok, reason = available(self)
    if not ok then return false, reason end
    local state = snapshot(self, data)
    if self.last > 0 then return false, "already_started" end
    return { set = state }
end

Ledger.load = require("mdst.persistence_group").load

return function(inventory, owner, allowed)
    local names = {}
    for _, name in ipairs(check.list(allowed, "reward names")) do
        names[check.id(name, "reward name")] = true
    end
    assert(next(names), "empty reward names")
    return setmetatable({
        inventory = inventory, owner = owner, allowed = names, last = 0, pending = {},
    }, Ledger)
end
