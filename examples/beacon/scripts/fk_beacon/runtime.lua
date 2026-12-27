return function(app, kit, chain)
    local function reputation(station, value)
        if value >= 7 then
            station:AddTag("fk_beacon_trusted")
        elseif station:HasTag("fk_beacon_trusted") then
            station:RemoveTag("fk_beacon_trusted")
        end
    end

    local function record(station)
        local ledger = kit.component:find(station, "fk_beacon_ledger")
        if ledger then ledger:Record() end
    end

    local function init(ledger, station)
        ledger.reputation = kit.attribute:attach(station, "fk_beacon_reputation")
        ledger.events = kit.event:attach(station, "fk_beacon_activity")
        ledger:Refresh()
    end

    local function cleanup(ledger, station)
        if ledger.events then ledger.events:detach() end
        if ledger.reputation then ledger.reputation:detach() end
        reputation(station, 0)
    end

    local function allowed(player, station)
        return station and station:IsValid() and station:HasTag("fk_beacon")
            and kit.component:find(station, "fk_beacon_ledger") ~= nil
            and not player:HasTag("playerghost") and player:GetDistanceSqToInst(station) <= 36
    end

    local function success(player, station)
        local ledger = kit.component:find(station, "fk_beacon_ledger")
        if ledger then ledger.events:emit("fk_beacon_trade", { player = player }) end
    end

    local listener = { event = "fk_beacon_trade", fn = record }
    if chain then
        app:attribute():new():set_id("fk_beacon_reputation"):set_base(0)
            :set_min(0):set_max(100):set_on_change(reputation):finish()
        app:event():new():set_id("fk_beacon_activity"):add_listener(listener):finish()
        app:component():new():set_id("fk_beacon_ledger"):set_replica(true)
            :add_prefab("fk_beacon"):set_init(init):set_cleanup(cleanup):finish()
        app:inventory():new():set_id("fk_beacon_flint")
            :add_cost("twigs", 1):add_reward("flint", 1):set_guard(allowed):set_on_success(success):finish()
    else
        app:add("attribute", {
            id = "fk_beacon_reputation", base = 0, min = 0, max = 100, on_change = reputation,
        })
        app:add("event", { id = "fk_beacon_activity", listeners = { listener } })
        app:add("component", {
            id = "fk_beacon_ledger", replica = true, prefabs = { "fk_beacon" }, init = init, cleanup = cleanup,
        })
        app:add("inventory", {
            id = "fk_beacon_flint", costs = { twigs = 1 }, rewards = { flint = 1 },
            guard = allowed, on_success = success,
        })
    end

    return function(player, station)
        local ok, reason = kit.inventory:exchange(player, "fk_beacon_flint", station)
        if ok then
            local ledger = kit.component:find(station, "fk_beacon_ledger")
            local score = ledger and ledger.reputation:get() or 0
            return true, "换得燧石，驿站声望 " .. score
        end
        if reason == "missing" then return false, "需要一根树枝" end
        if reason == "full" then return false, "请先腾出背包空间" end
        return false, "请靠近驿站再试"
    end
end
