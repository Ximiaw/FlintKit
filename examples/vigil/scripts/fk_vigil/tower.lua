local function enter(tower, state)
    state.left = state.left or 240
    tower.Light:SetRadius(tower.fk_regime == "warm" and 4 or 7)
    tower.Light:Enable(true)
    tower.AnimState:PlayAnimation("lit", true)
end

local function leave(tower)
    tower.Light:Enable(false)
    tower.AnimState:PlayAnimation("idle", true)
end

local function lamp(tower)
    return tower.components.fkv_lamp
end

local function allowed(p, tower)
    return tower and tower:IsValid() and tower:HasTag("fkv_tower") and lamp(tower)
        and p:GetDistanceSqToInst(tower) <= 25
end

local function rules(game)
    local function tick(tower, state, players)
        if tower.fkv_run then return end
        state.left = state.left - 1
        if tower.fk_regime == "warm" and state.left % 10 == 0 then
            for _, p in ipairs(players) do
                if game.alive(p) and p:GetDistanceSqToInst(tower) <= 16
                    and (p.fkv.next_warm or 0) <= game.G.GetTime() then
                    p.components.sanity:DoDelta(1)
                    p.fkv.next_warm = game.G.GetTime() + 9
                end
            end
        end
        if state.left <= 0 then lamp(tower):Set(nil) end
    end
    for _, id in ipairs({ "warm", "far" }) do
        game.declare("regimes", { id = id, enter = enter, leave = leave, tick = tick })
    end
    game.declare("component", {
        id = "fkv_lamp", prefabs = { "fkv_tower" },
        init = function(controller, tower)
            controller:Configure(game.kit.regimes.definitions, function() return game.G.AllPlayers end)
            tower:DoTaskInTime(0, function() controller:OnPostInit() end)
        end,
        cleanup = function(controller, tower)
            if tower.fkv_run then tower.fkv_run:fail("extinguished") end
            controller:OnRemoveFromEntity()
        end,
    })
    game.declare("inventory", {
        id = "fuel", costs = { fkv_pollen = 1 },
        guard = function(p, tower)
            return game.alive(p) and allowed(p, tower) and not tower.fkv_run
                and (not tower.fk_regime_state or tower.fk_regime_state.left <= 720)
        end,
        on_success = function(p, tower)
            if tower.fk_regime_state then
                tower.fk_regime_state.left = tower.fk_regime_state.left + 240
            else
                lamp(tower):Set("far")
            end
            p:PushEvent("fkv_fed")
            game.kit.effects:play("flash", tower)
        end,
    })
end

local function sync(p, view, reason)
    if not p:IsValid() or not p.fkv_net.inst then return end
    local closed = reason == "denied" and "离塔太远" or "右键灯塔，添粉或开始守夜"
    local lines = { view and view.revision or 0, view and view.text or closed }
    for _, option in ipairs(view and view.options or {}) do lines[#lines + 1] = option end
    p.fkv_net:set("menu", table.concat(lines, "\n"))
end

return function(game)
    local kit, declare = game.kit, game.declare
    rules(game)
    local function switch(p, tower)
        if not tower.fk_regime_state or tower.fkv_run then
            game.message(p, "请在点亮后、守夜前切换")
            return false
        end
        lamp(tower):Set(tower.fk_regime == "warm" and "far" or "warm", tower.fk_regime_state)
    end
    local function feed(p, tower)
        local ok, reason = kit.inventory:exchange(p, "fuel", tower)
        if not ok then game.message(p, reason == "missing" and "缺少灯花粉" or "已满或有人守夜") end
        return ok
    end
    local function start(p, tower, eclipse)
        local ok, why = game.start(p, tower, eclipse)
        if not ok then game.message(p, why) end
        return ok
    end
    local function text(_, tower)
        if tower.fkv_run then return "有人守夜中，稍后再来" end
        if not tower.fk_regime_state then return "冷灯 · 添入一撮灯花粉" end
        local kind = tower.fk_regime == "warm" and "暖灯 · 近塔回理智" or "远灯 · 大范围照明"
        return kind .. " · 余 " .. tower.fk_regime_state.left .. " 秒"
    end
    local nodes = {
        home = { text = text, options = {
            { label = "添粉 ×1  ·  加 240 秒", next = "home", run = feed },
            { label = "切换暖灯 / 远灯", next = "home", run = switch },
            { label = "准备守夜  ·  选择难度", next = "confirm" },
            { label = "离开灯塔" },
        } },
        confirm = { text = "队友须准备并靠近。准备好了吗？", options = {
            { label = "敲钟迎敌  ·  60 秒灯油", run = start },
            { label = "月蚀  ·  180 秒灯油  ·  双倍掉落",
                when = function(p) return p.fkv.wins > 0 end,
                run = function(p, tower) return start(p, tower, true) end },
            { label = "再等等", next = "home" },
        } },
    }
    declare("dialogue", {
        id = "lamp", start = "home", nodes = nodes, timeout = 45, range = 5, on_change = sync,
        guard = function(p, tower) return game.alive(p) and not p.fkv.run and allowed(p, tower) end,
    })
    declare("action", {
        id = "fkv_light", label = "拨灯", kind = "SCENE", component = "inspectable",
        right = true, priority = 3, distance = 2, range = 4, graphs = {},
        available = function(_, target) return target:HasTag("fkv_tower") end,
        perform = function(act)
            kit.dialogue:close(act.doer)
            return kit.dialogue:open("lamp", act.doer, act.target)
        end,
    })
    for _, graph in ipairs({ "wilson", "wilson_client" }) do
        declare("stategraph", { graph = graph, handlers = { { action = "fkv_light", state = "doshortaction" } } })
    end
    declare("rpc", {
        name = "choose", to = "server", guard = game.alive, interval = .15,
        params = { { type = "integer", min = 1, max = 4 }, { type = "integer", min = 1, max = 2147483647 } },
        fn = function(p, index, revision) return kit.dialogue:choose(p, revision, index) end,
    })
end
