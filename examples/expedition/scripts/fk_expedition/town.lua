-- 星砂是训练存档内的个人材料。玩家只能用游戏币按固定价买卖。
local labels = { open = "可接", active = "待通关", ready = "可领奖", done = "已交付" }
local refusal = {
    coins = "游戏币不足", stock = "星砂已售罄", items = "还没有星砂",
    sequence = "请求已处理或过期", inactive = "现在无法交易",
}

local function trade(player, action, request)
    local shop = player.fk_shop
    if request == nil then request = shop:next_request() end
    local ok, result = shop[action](shop, "stardust", 1, request)
    if not ok then return false, refusal[result] or "这次交易未成交" end
    if action == "buy" then return true, "购入星砂，消耗 5 币" end
    return true, "卖出星砂，获得 2 币"
end

return function(app, kit, G, chain)
    local goods = { { id = "stardust", buy = 5, sell = 2, stock = 12 } }

    local objectives = { { id = "victory", event = "fk_cleared" } }
    local function can_claim(player)
        if type(player.fk_xp) ~= "function" then return false, "career" end
        return player.fk_shop:balance() <= 2147483647 - 20, "overflow"
    end
    local function reward(player)
        assert(player.fk_shop:credit(20))
        player.fk_xp(30)
    end

    if chain then
        app:economy():new():set_id("fk_market"):set_coins(60):set_refresh(90):set_goods(goods):finish()
        app:quest():new()
            :set_id("fk_clear"):set_repeatable(true):set_objectives(objectives)
            :set_can_claim(can_claim):set_reward(reward):finish()
    else
        app:add("economy", { id = "fk_market", coins = 60, refresh = 90, goods = goods })
        app:add("quest", {
            id = "fk_clear", repeatable = true, objectives = objectives, can_claim = can_claim, reward = reward,
        })
    end

    local town = {}
    function town.init(player)
        if not G.TheWorld.ismastersim then return end
        player.fk_shop = kit.economy:attach(player, "fk_market")
        player.fk_quest = kit.quest:attach(player, "fk_clear")
        player.fk_spend = function(n) return player.fk_shop:spend("stardust", n) end
    end

    function town.accept(player)
        if player.fk_quest:accept() then return true, "已接取，通关一次副本" end
        return false, "已有任务，请先通关并领奖"
    end

    function town.claim(player)
        local ok, reason = player.fk_quest:claim()
        if ok then return true, "获得 20 币和至多 30 经验" end
        if reason == "career" then return false, "职业尚未就绪，请稍候" end
        if reason == "overflow" then return false, "游戏币已满" end
        return false, "请先接取任务并通关"
    end

    function town.buy(player, request) return trade(player, "buy", request) end
    function town.sell(player, request) return trade(player, "sell", request) end

    function town.status(player)
        local shop = player.fk_shop
        return ("币%d  星砂%d  库存%d  任务%s"):format(
            shop:balance(), shop:count("stardust"), shop:stock("stardust"), labels[player.fk_quest:state()])
    end

    function town.save(player)
        return { shop = player.fk_shop:save(), quest = player.fk_quest:save() }
    end

    function town.load(player, data)
        player.fk_shop:load(data.shop)
        player.fk_quest:load(data.quest)
    end
    return town
end
