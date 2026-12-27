-- 用原版 Has / ConsumeByName 的相同范围结算材料，不从已打开的箱子里扣款。
local check = require("mdst.check")
local methods = require("mdst.methods")("id costs rewards guard on_success", nil, {
    cost = "costs", reward = "rewards",
})
local Inventory = {}
Inventory.__index = Inventory

local function amount(n)
    assert(check.number(n, "amount", 1, 2147483647) % 1 == 0, "amount must be integral")
    return n
end

local function entries(map, kind)
    local list, total = {}, 0
    if map ~= nil then
        for name, n in pairs(check.type(map, "table", kind)) do
            list[#list + 1] = { name = check.id(name, kind), n = amount(n) }
            total = total + n
        end
    end
    -- 普通奖励逐件检查容量，限制单次同步生成的实体总数。
    if kind == "rewards" then assert(total <= 256, "too many rewards") end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function inventory(self, inst)
    if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
    if not inst or not inst:IsValid() then return nil, "invalid" end
    if not inst.components.inventory then return nil, "inventory" end
    return inst.components.inventory
end

local function count(inv, name)
    local _, n = inv:Has(name, 1)
    return n
end

function Inventory:count(inst, name)
    local inv, why = inventory(self, inst)
    if not inv then return nil, why end
    return count(inv, check.id(name, "item"))
end

function Inventory:has(inst, name, n)
    local inv, why = inventory(self, inst)
    if not inv then return false, why end
    return inv:Has(check.id(name, "item"), n == nil and 1 or amount(n))
end

local function affordable(inv, costs)
    for _, cost in ipairs(costs) do
        if not inv:Has(cost.name, cost.n) then return false, "missing", cost.name end
    end
    return true
end

function Inventory:can_pay(inst, id)
    local inv, why = inventory(self, inst)
    if not inv then return false, why end
    return affordable(inv, assert(self.definitions[id], "unknown inventory").costs)
end

-- GiveItem 可能合并到现有堆并销毁新实体，回退时只恢复该堆的数量。
local function destination(inv, item)
    if not item.components.stackable then return end
    local slot, container = inv:GetNextAvailableSlot(item)
    if not slot then return end
    local current
    if container == inv.itemslots or container == inv.equipslots then
        current = container[slot]
    else
        current = container:GetItemInSlot(slot)
    end
    if current and current.components.stackable then
        return current, current.components.stackable:StackSize()
    end
end

local function rollback(pending)
    for i = #pending, 1, -1 do
        local entry = pending[i]
        if entry.item:IsValid() then
            entry.item:Remove()
        elseif entry.stack and entry.stack:IsValid() then
            local stack = entry.stack.components.stackable
            if stack:StackSize() == entry.before + 1 then stack:SetStackSize(entry.before) end
        end
    end
end

local function deliver(self, inv, name, pending)
    local item = self.ctx:api("SpawnPrefab")(name)
    if not item or not item:IsValid() then return false, "spawn" end
    local entry = { item = item }
    pending[#pending + 1] = entry
    if not item.components.inventoryitem then return false, "item" end
    if item.components.stackable and item.components.stackable:StackSize() ~= 1 then return false, "stack" end
    if inv:CanAcceptCount(item, 1) < 1 then return false, "full" end
    entry.stack, entry.before = destination(inv, item)
    if not inv:GiveItem(item) then return false, "delivery" end
    return true
end

local function execute(tx, self, inst, inv, offer, target)
    if offer.guard then
        local ok, why = offer.guard(inst, target)
        if not ok then return false, why or "denied" end
    end
    if inventory(self, inst) ~= inv then return false, "invalid" end
    local ok, why, name = affordable(inv, offer.costs)
    if not ok then return false, why, name end
    for _, reward in ipairs(offer.rewards) do
        for _ = 1, reward.n do
            ok, why = deliver(self, inv, reward.name, tx.pending)
            if not ok then return false, why, reward.name end
        end
    end
    -- 拾取会同步发送事件，可能已使材料或背包失效。
    if inventory(self, inst) ~= inv then return false, "invalid" end
    ok, why, name = affordable(inv, offer.costs)
    if not ok then return false, why, name end
    for _, cost in ipairs(offer.costs) do
        local before = count(inv, cost.name)
        if before < cost.n then return false, "changed", cost.name end
        inv:ConsumeByName(cost.name, cost.n)
        if count(inv, cost.name) ~= before - cost.n then return false, "changed", cost.name end
    end
    tx.committed = true
    if offer.on_success then offer.on_success(inst, target) end
    return true
end

local function transact(self, inst, offer, target)
    local inv, reason = inventory(self, inst)
    if not inv then return false, reason end
    if self.busy[inst] then return false, "busy" end
    local tx = { pending = {} }
    self.busy[inst] = true
    local ok, result, why, name = pcall(execute, tx, self, inst, inv, offer, target)
    local clean, err = true, nil
    if not tx.committed then clean, err = pcall(rollback, tx.pending) end
    self.busy[inst] = nil
    if not ok then error(result, 0) end
    if not clean then error(err, 0) end
    return result, why, name
end

function Inventory:exchange(inst, id, target)
    return transact(self, inst, assert(self.definitions[id], "unknown inventory"), target)
end

function Inventory:give(inst, name, n)
    local rewards = entries({ [check.id(name, "item")] = n == nil and 1 or n }, "rewards")
    return transact(self, inst, { costs = {}, rewards = rewards })
end

function Inventory:ledger(inst, allowed)
    local inv, reason = inventory(self, inst)
    if not inv then return nil, reason end
    return require("mdst.rewards")(self, inst, allowed)
end

function Inventory:consume(inst, name, n)
    local costs = entries({ [check.id(name, "item")] = n == nil and 1 or n }, "costs")
    return transact(self, inst, { costs = costs, rewards = {} })
end

function Inventory.adapter()
    local adapter = setmetatable({ methods = methods, definitions = {}, busy = {} }, Inventory)
    function adapter.prepare(ctx, c)
        ctx:claim("inventory", check.id(c.id, "inventory.id"))
        if c.guard ~= nil then check.type(c.guard, "function", "inventory.guard") end
        if c.on_success ~= nil then check.type(c.on_success, "function", "inventory.on_success") end
        local costs, rewards = entries(c.costs, "costs"), entries(c.rewards, "rewards")
        assert(#costs + #rewards > 0, "inventory needs costs or rewards")
        if #rewards > 0 then ctx:api("SpawnPrefab") end
        for _, cost in ipairs(costs) do
            assert(not c.rewards or not c.rewards[cost.name], "item is both cost and reward")
        end
        return function()
            adapter.ctx = ctx
            adapter.definitions[c.id] = {
                costs = costs, rewards = rewards, guard = c.guard, on_success = c.on_success,
            }
        end
    end
    return adapter
end

return Inventory
