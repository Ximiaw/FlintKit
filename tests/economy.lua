local test = require("tests.test")
local mdst = require("mdst")
local Economy = require("mdst.economy")

local function player()
    local p = {}
    function p:IsValid() return not self.removed end
    function p:HasTag(name) return self[name] end
    function p:ListenForEvent(name, fn) self[name] = fn end
    function p:RemoveEventCallback(name, fn) assert(self[name] == fn) self[name] = nil end
    return p
end

local function fixture(options, client)
    local world = { ismastersim = not client, time = 0 }
    local app = mdst.new({ TheWorld = world, GetTime = function() return world.time end })
    local adapter = Economy.adapter()
    local config = {
        id = "village", coins = 20, refresh = 30,
        goods = { { id = "dust", buy = 3, sell = 1, stock = 5 }, { id = "seed", buy = 7, initial = 1 } },
    }
    for k, v in pairs(options or {}) do config[k] = v end
    app:use("economy", adapter, 27):add("economy", config):finish()
    local p = player()
    return adapter:attach(p, "village"), p, adapter, world
end

test("economy preflights price, stock, duplication, refresh dependency and config copies", function()
    local good = { id = "key", buy = 2 }
    for _, invalid in ipairs({
        { id = "village" }, { refresh = 1 }, { refresh = false }, { coins = -1 }, { can_trade = false },
        { goods = {} }, { goods = { good, good } }, { goods = { { id = "a", buy = 0 } } },
        { goods = { { id = "a", buy = 2, sell = 3 } } }, { goods = { { id = "a", buy = 2, stock = .25 } } },
    }) do
        local app, adapter = mdst.new({}), Economy.adapter()
        app:use("economy", adapter, 27):add("economy", { id = "village", goods = { good } })
        invalid.id, invalid.goods = invalid.id or "other", invalid.goods or { good }
        app:add("economy", invalid)
        test.raises("prepare economy[2]", function() app:finish() end)
        assert(not next(adapter.definitions))
    end
    local shop = fixture({ goods = { good } })
    good.buy = 99
    assert(shop:price("key") == 2 and shop:stock("key") == math.huge)
end)

test("economy buys and sells at configured prices with bounded stock and replay checks", function()
    local shop, p = fixture({ on_trade = function(inst, receipt) inst.receipt = receipt end })
    local ok, reason = shop:buy("dust", 3, 2)
    assert(not ok and reason == "sequence")
    assert(shop:buy("dust", 3, 1))
    assert(p.receipt.total == 9 and p.receipt.balance == 11 and p.receipt.request == 1)
    assert(not shop:buy("dust", 3, 1) and not shop:sell("dust", 3, 1))
    assert(shop:balance() == 11 and shop:count("dust") == 3 and shop:stock("dust") == 2)
    ok, reason = shop:buy("dust", 3, 2)
    assert(not ok and reason == "stock" and shop:next_request() == 3)
    assert(shop:sell("dust", 2, 3))
    assert(shop:balance() == 13 and shop:count("dust") == 1 and shop:stock("dust") == 4)
    assert(not shop:sell("dust", 2, 4) and not shop:buy("dust", 3, 2))
    assert(shop:give("dust", 5) and shop:sell("dust", 6, 5) and shop:stock("dust") == 5)
    assert(shop:count("dust") == 0 and shop:balance() == 19)
    assert(not shop:sell("seed", 1, 6) and shop:next_request() == 6)
    assert(shop:buy("seed", 1, 6) and shop:count("seed") == 2 and shop:stock("seed") == math.huge)
end)

test("economy rejects malformed quantities, overflow, unknown goods and insufficient funds", function()
    local shop = fixture({ coins = 0 })
    for _, bad in ipairs({ -1, 0, 0.1, math.huge, 0/0, "2", true, {}, 2147483648 }) do
        assert(not shop:buy("dust", bad, 1) and not shop:credit(bad))
        assert(not shop:buy("dust", 1, bad) and not shop:spend("seed", bad))
    end
    assert(not shop:buy("dust", 1) and not shop:buy("unknown", 1, 1) and not shop:buy("dust", 2147483647, 1))
    assert(shop:next_request() == 1 and not shop:buy("dust", 1, 1))
    assert(shop:balance() == 0 and shop:stock("dust") == 5 and not shop:debit(1))
    assert(shop:credit(2147483647) and not shop:credit(1))
    assert(not shop:buy("dust", 1, 1) and not shop:give(nil, 1) and not shop:spend(false, 1))
    assert(shop:give("dust", 2147483647) and not shop:give("dust", 1))
    assert(not shop:sell("dust", 1, 2) and not shop:buy("dust", 1, 3))
    assert(shop:debit(2147483647) and shop:balance() == 0 and shop:spend("dust", 2147483647))
    assert(shop:stock("dust") == 5 and not shop:spend("dust", 1))
end)

test("economy repeats refresh windows in simulation time, freezing remaining time on save", function()
    local shop, _, _, clock = fixture({})
    assert(shop:buy("dust", 5, 1) and shop:stock("dust") == 0)
    clock.time = 17
    local data = shop:save()
    assert(data.remaining == 13)
    clock.time = 75
    assert(shop:stock("dust") == 5 and shop:save().remaining == 15)
    assert(shop:load(data) and not shop:buy("dust", 1, 1))
    data.items.dust, data.stock.dust = 0, 5
    clock.time = 87
    assert(shop:count("dust") == 5 and shop:stock("dust") == 0)
    clock.time = 88
    assert(shop:stock("dust") == 5 and shop:save().remaining == 30)
    local bad = shop:save()
    bad.coins, bad.stock.dust = 10, 6
    test.raises("invalid stock", function() shop:load(bad) end)
    bad.stock.dust, bad.remaining = 1, 31
    test.raises("remaining", function() shop:load(bad) end)
    assert(shop:balance() == 5 and shop:stock("dust") == 5)
end)

test("economy guards transactions and preserves committed receipts when notifications fail", function()
    local shop, p
    shop, p = fixture({
        can_trade = function(inst, action, id, n, total)
            assert(action == "buy" and id == "dust" and n == 1 and total == 3)
            assert(not shop:buy("dust", 1, 2) and not shop:credit(3) and not shop:load({}))
            return inst.unlocked, "locked"
        end,
        on_trade = function()
            assert(not shop:sell("dust", 1, shop:next_request()) and not shop:spend("dust", 1))
            error("callback failed")
        end,
    })
    local ok, err = shop:buy("dust", 1, 1)
    assert(not ok and err == "locked" and shop:balance() == 20)
    p.unlocked = true
    test.raises("callback failed", function() shop:buy("dust", 1, 2) end)
    assert(shop:next_request() == 3 and not shop:buy("dust", 1, 2))
    assert(shop:balance() == 17 and shop:stock("dust") == 4 and shop:count("dust") == 1)
    assert(shop:credit(1) and shop:balance() == 18)
end)

test("economy isolates entities, refuses client writes and detaches on removal", function()
    local client, _, api = fixture({}, true)
    assert(not client and not api:attach(player(), "village"))
    local shop, p, adapter, world = fixture({})
    local other = adapter:attach(player(), "village")
    assert(shop == adapter:attach(p, "village") and shop ~= other)
    assert(other:buy("dust", 1, 1) and shop:stock("dust") == 5)
    p.playerghost = true
    assert(not shop:buy("dust", 1, 1))
    p.playerghost = nil
    world.ismastersim = false
    assert(not shop:credit(1) and not shop:load({}) and not shop:buy("seed", 1, 1))
    world.ismastersim = true
    p:onremove()
    p.removed = true
    assert(not shop:credit(1) and not p.onremove and not shop:detach() and not adapter:attach(p, "village"))
end)
