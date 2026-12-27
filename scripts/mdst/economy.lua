-- 实体私有的游戏币、虚拟材料和商店库存。交易参数只接受商品编号、数量和请求序号。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id coins goods refresh can_trade on_trade",
    { good = "goods" }
)
local Economy, Shop = {}, {}
Shop.__index = Shop
local MAX = 2147483647

local function amount(n, min)
    return type(n) == "number" and n >= min and n <= MAX and n % 1 == 0
end

local function validate(c)
    check.id(c.id, "economy.id")
    if c.coins == nil then c.coins = 0 end
    assert(amount(c.coins, 0), "invalid starting coins")
    if c.refresh ~= nil then assert(check.number(c.refresh, "refresh") >= 1, "refresh must be at least 1") end
    for _, key in ipairs({ "can_trade", "on_trade" }) do
        if c[key] ~= nil then check.type(c[key], "function", key) end
    end
    assert(#check.list(c.goods, "goods") > 0, "empty goods")
    local goods = {}
    for _, spec in ipairs(c.goods) do
        check.type(spec, "table", "goods entry")
        local id = check.id(spec.id, "goods.id")
        assert(not goods[id], "duplicate goods " .. id)
        assert(amount(spec.buy, 1), "invalid buy price")
        if spec.sell ~= nil then assert(amount(spec.sell, 1) and spec.sell <= spec.buy, "invalid sell price") end
        if spec.stock ~= nil then assert(amount(spec.stock, 1), "invalid stock") end
        local initial = spec.initial
        if initial == nil then initial = 0 end
        assert(amount(initial, 0), "invalid initial amount")
        goods[id] = { buy = spec.buy, sell = spec.sell, stock = spec.stock, initial = initial }
    end
    c.goods = goods
end

local function available(self)
    if self.closed or not self.ctx:need("TheWorld").ismastersim or not self.inst:IsValid() then return false end
    local inst = self.inst
    local health = inst.components and inst.components.health
    return not inst:HasTag("playerghost") and not inst:HasTag("INLIMBO") and not (health and health:IsDead())
end

-- 用模拟时钟按需结算，跨过多个周期也只需重置一次，不给每位玩家挂计时器。
local function refresh(self)
    if not self.deadline or self.closed or not self.ctx:need("TheWorld").ismastersim then return end
    local now = self.config.now()
    if now >= self.deadline then
        for id, good in pairs(self.config.goods) do self.inventory[id] = good.stock end
        local period = self.config.refresh
        self.deadline = now + period - (now - self.deadline) % period
    end
end

function Shop:balance() return self.coins end
function Shop:count(id) return self.items[id] end
function Shop:next_request() return self.sequence + 1 end

function Shop:price(id)
    local good = self.config.goods[id]
    if good then return good.buy, good.sell end
end

function Shop:stock(id)
    if not self.config.goods[id] then return nil end
    refresh(self)
    return self.inventory[id] or math.huge
end

local function adjust(self, id, n, sign)
    if self.busy then return false, "busy" end
    if not available(self) then return false, "inactive" end
    if not amount(n, 1) then return false, "amount" end
    local old = self.coins
    if id ~= nil then
        old = self.items[id]
        if not old then return false, "unknown" end
    end
    local value = old + sign * n
    if value < 0 then return false, id and "items" or "coins" end
    if value > MAX then return false, "overflow" end
    if id then self.items[id] = value else self.coins = value end
    return true, value
end

function Shop:credit(n) return adjust(self, nil, n, 1) end
function Shop:debit(n) return adjust(self, nil, n, -1) end
function Shop:give(id, n)
    if not id then return false, "unknown" end
    return adjust(self, id, n, 1)
end
function Shop:spend(id, n)
    if not id then return false, "unknown" end
    return adjust(self, id, n, -1)
end

local function trade(self, action, id, n, request)
    if not amount(request, 1) or request ~= self:next_request() then return false, "sequence" end
    if not amount(n, 1) then return false, "amount" end
    local good = self.config.goods[id]
    if not good then return false, "unknown" end
    local price = good[action]
    if not price then return false, "not_for_sale" end
    if n > math.floor(MAX / price) then return false, "overflow" end

    -- 消费合法请求号。即使因余额、库存或权限失败，迟到的副本也不会在条件改变后成交。
    self.sequence = request
    local total = n * price
    local stock = self:stock(id)
    local delta = action == "buy" and n or -n
    local coins = self.coins - price * delta
    local items = self.items[id] + delta
    if stock < delta then return false, "stock" end
    if coins < 0 then return false, "coins" end
    if items < 0 then return false, "items" end
    if coins > MAX or items > MAX then return false, "overflow" end
    local c = self.config
    if c.can_trade then
        local ok, reason = c.can_trade(self.inst, action, id, n, total)
        if not ok then return false, reason or "denied" end
        if not available(self) then return false, "inactive" end
    end
    self.coins, self.items[id] = coins, items
    if good.stock then self.inventory[id] = math.min(good.stock, stock - delta) end
    local receipt = {
        action = action, id = id, amount = n, total = total, request = request, balance = coins, count = items,
    }
    if c.on_trade then c.on_trade(self.inst, receipt) end
    return true, receipt
end

local function guarded(self, action, ...)
    if self.busy then return false, "busy" end
    if not available(self) then return false, "inactive" end
    self.busy = true
    local ok, result, info = pcall(trade, self, action, ...)
    self.busy = nil
    if not ok then error(result, 0) end
    return result, info
end

function Shop:buy(id, n, request) return guarded(self, "buy", id, n, request) end
function Shop:sell(id, n, request) return guarded(self, "sell", id, n, request) end

function Shop:save()
    refresh(self)
    local data = { coins = self.coins, sequence = self.sequence, items = {}, stock = {} }
    for id in pairs(self.config.goods) do
        data.items[id], data.stock[id] = self.items[id], self.inventory[id]
    end
    if self.deadline then data.remaining = math.max(0, self.deadline - self.config.now()) end
    return data
end

function Shop:prepare_load(data)
    if self.closed or self.busy or not self.ctx:need("TheWorld").ismastersim then return false end
    check.type(data, "table", "economy save")
    assert(amount(data.coins, 0) and amount(data.sequence, 0), "invalid coins or sequence")
    check.type(data.items, "table", "items")
    check.type(data.stock, "table", "stock")
    local items, inventory, deadline = {}, {}, nil
    for id, good in pairs(self.config.goods) do
        assert(amount(data.items[id], 0), "invalid items " .. id)
        items[id] = data.items[id]
        if good.stock then
            assert(amount(data.stock[id], 0) and data.stock[id] <= good.stock, "invalid stock " .. id)
            inventory[id] = data.stock[id]
        end
    end
    if self.config.refresh then
        deadline = self.config.now() + check.number(data.remaining, "remaining", 0, self.config.refresh)
    end
    return {
        set = {
            coins = data.coins, sequence = data.sequence, items = items, inventory = inventory, deadline = deadline,
        },
        clear = deadline == nil and { "deadline" } or nil,
    }
end

Shop.load = require("mdst.persistence_group").load

function Shop:detach()
    if self.closed then return false end
    self.closed = true
    self.inst:RemoveEventCallback("onremove", self.onremove)
    self.config.controllers[self.inst] = nil
    return true
end

function Economy.adapter()
    local adapter = { definitions = {} }
    function adapter.prepare(ctx, c)
        validate(c)
        ctx:claim("economy", c.id)
        if c.refresh then c.now = ctx:api("GetTime") end
        return function()
            c.controllers = setmetatable({}, { __mode = "kv" })
            adapter.ctx, adapter.definitions[c.id] = ctx, c
        end
    end
    function adapter:attach(inst, id)
        local c = assert(self.definitions[id], "unknown economy " .. tostring(id))
        if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        if c.controllers[inst] then return c.controllers[inst] end
        local ctl = setmetatable({
            ctx = self.ctx, config = c, inst = inst, coins = c.coins, items = {}, inventory = {}, sequence = 0,
        }, Shop)
        for name, good in pairs(c.goods) do
            ctl.items[name], ctl.inventory[name] = good.initial, good.stock
        end
        if c.refresh then ctl.deadline = c.now() + c.refresh end
        c.controllers[inst] = ctl
        ctl.onremove = function() ctl:detach() end
        inst:ListenForEvent("onremove", ctl.onremove)
        return ctl
    end
    adapter.methods = methods
    return adapter
end

return Economy
