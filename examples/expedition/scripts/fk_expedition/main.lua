local function alive(p)
    return p and p:IsValid() and p.fk_shop and p:HasTag("player") and not p:HasTag("playerghost")
        and not p:HasTag("INLIMBO") and p.components.health and not p.components.health:IsDead()
end

local function set(net, key, value)
    if net:get(key) ~= value then net:set(key, value) end
end

local function valid(data)
    local origin = data.origin
    return type(data.town) == "table" and type(data.growth) == "table" and type(data.ruins) == "table"
        and (origin == nil or (type(origin) == "table" and type(origin.x) == "number" and type(origin.z) == "number"))
end

return function(app, G, chain)
    local kit = require("mdst.adventure")(app)
    local base = require("mdst.foundations")(app, { "combat", "network", "persistence" })
    kit.combat = base.combat
    local town = require("fk_expedition.town")(app, kit, G, chain)
    local growth = require("fk_expedition.growth")(app, kit, G, chain)
    local ruins = require("fk_expedition.ruins")(app, kit, G, chain)
    local actions = {
        accept = town.accept, claim = town.claim, buy = town.buy, sell = town.sell,
        equip = growth.equip, upgrade = growth.upgrade, socket = growth.socket,
        promote = growth.promote, train = growth.train,
        enter = ruins.enter, strike = ruins.strike, leave = ruins.leave, travel = require("fk_expedition.travel")(G),
    }

    local explorer_fields = {
        { name = "town", type = "string" }, { name = "growth", type = "string" },
        { name = "ruins", type = "string" }, { name = "hint", type = "string" },
        { name = "run", type = "string" }, { name = "quest", type = "string" },
        { name = "away", type = "bool" }, { name = "equipped", type = "bool" },
        { name = "power", type = "byte" }, { name = "request", type = "uint" },
    }

    if chain then
        app:network():new():set_id("fk_explorer"):set_fields(explorer_fields):finish()
    else
        app:add("network", { id = "fk_explorer", fields = explorer_fields })
    end

    local function refresh(p, hint)
        local net = p.fk_explorer
        set(net, "town", town.status(p))
        set(net, "growth", growth.status(p))
        set(net, "ruins", ruins.status(p))
        set(net, "run", p.fk_ruins.state)
        set(net, "quest", p.fk_quest:state())
        set(net, "away", p.fk_origin ~= nil)
        set(net, "equipped", p.fk_gear:equipped("weapon") ~= nil)
        set(net, "power", p.fk_power)
        set(net, "request", p.fk_shop:next_request())
        if hint then
            p.fk_hint_until = G.GetTime() + 4
            set(net, "hint", hint)
        elseif not (p.fk_record and p.fk_record.blocked) and G.GetTime() >= (p.fk_hint_until or 0) then
            set(net, "hint", "")
        end
    end

    local function explorer_save(p)
        return { town = town.save(p), growth = growth.save(p), ruins = ruins.save(p), origin = p.fk_origin }
    end
    local function explorer_load(p, data)
        -- 存档继续按场景分组，读档时用同一批次提交，避免遗迹损坏时提前恢复商店和装备。
        base.persistence:load_group(p, { "fk_shop", "fk_quest", "fk_gear", "fk_career", "fk_ruins" }, {
            fk_shop = data.town.shop, fk_quest = data.town.quest,
            fk_gear = data.growth.gear, fk_career = data.growth.career, fk_ruins = data.ruins,
        })
        p.fk_origin = data.origin
        refresh(p, p.fk_origin and "星林往返可回到出发地" or "进度已恢复")
    end
    local function explorer_on_error(p, err)
        print("[fk_expedition] " .. tostring(err))
        set(p.fk_explorer, "hint", "进度加载失败，已保留原始存档")
    end

    local function player_callback(p)
        p.fk_explorer = base.network:attach(p, "fk_explorer")
        if not G.TheWorld.ismastersim then return end
        town.init(p)
        growth.init(p)
        refresh(p, "接取委托后，挑战两室遗迹")
        p.fk_record = base.persistence:attach(p, "fk_explorer")
        p:DoPeriodicTask(.5, function() if p:IsValid() then refresh(p) end end)
    end

    local function rpc_guard(p, action, ...)
        if type(action) ~= "string" or not actions[action] or not alive(p)
            or p.fk_record.blocked or G.GetTime() < (p.fk_next_action or 0) then return false end
        if action == "buy" or action == "sell" then
            return select("#", ...) == 1 and (...) == p.fk_shop:next_request()
        end
        return select("#", ...) == 0
    end
    local function rpc_callback(p, action, request)
        p.fk_next_action = G.GetTime() + .2
        local ok, hint = actions[action](p, request)
        if ok and action == "train" then p:PushEvent("fk_trained") end
        refresh(p, hint)
        return ok
    end

    if chain then
        app:persistence():new()
            :set_id("fk_explorer"):set_validate(valid):set_protect_load(true)
            :set_save(explorer_save):set_load(explorer_load):set_on_error(explorer_on_error):finish()
        app:hooks():new():set_kind("player"):set_fn(player_callback):finish()
        app:rpc():new():set_to("server"):set_name("act"):set_guard(rpc_guard):set_fn(rpc_callback):finish()
    else
        app:add("persistence", {
            id = "fk_explorer", validate = valid, protect_load = true, save = explorer_save, load = explorer_load,
            on_error = explorer_on_error,
        })
        app:add("hooks", { kind = "player", fn = player_callback })
        app:add("rpc", { to = "server", name = "act", guard = rpc_guard, fn = rpc_callback })
    end
    require("fk_expedition.panel")(app, chain)
end
