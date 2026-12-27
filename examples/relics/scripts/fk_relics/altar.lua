local offerings = {
    redgem = "volcano", bluegem = "frost", orangegem = "storm",
    yellowgem = "day", purplegem = "night", opalpreciousgem = "moon", greengem = "life",
}
local labels = {
    volcano = "火山季", frost = "寒冰季", storm = "风暴季", day = "永日",
    night = "永夜", moon = "永月", life = "生命保护",
}
local colors = {
    volcano = {1, .35, .22}, frost = {.5, .8, 1}, storm = {1, .6, .2}, day = {1, 1, .3},
    night = {.8, .4, 1}, moon = {.7, 1, 1}, life = {.4, 1, .4},
}
local legend = "红火山，蓝寒冰，橙风暴，黄永日，紫永夜，彩虹永月，绿护生。献燧石解除。"

local function players(G)
    local alive = {}
    for _, p in ipairs(G.AllPlayers) do
        if p:IsValid() and not p:HasTag("playerghost") and p.components.health
            and not p.components.health:IsDead() then
            alive[#alive + 1] = p
        end
    end
    return alive
end

local function altar(inst, G)
    local world = G.TheWorld
    local controller = world.components.fk_regimes
    local function update()
        local color = colors[world.fk_regime] or { 1, 1, 1 }
        inst.AnimState:SetMultColour(color[1], color[2], color[3], 1)
    end
    inst:ListenForEvent("fk_regime_changed", update, world)
    update()
    inst.components.inspectable.descriptionfn = function()
        return "当前：" .. (labels[world.fk_regime] or "平静") .. "。" .. legend
    end
    local trader = inst.components.trader
    trader.acceptnontradable = true
    trader:SetAcceptTest(function(_, item, giver)
        return controller ~= nil and giver ~= nil and giver:HasTag("player") and not giver:HasTag("playerghost")
            and (offerings[item.prefab] ~= nil or item.prefab == "flint")
            and controller:CanSet(offerings[item.prefab])
    end)
    trader:SetOnRefuse(function(_, giver)
        if giver and giver.components.talker then giver.components.talker:Say(legend) end
    end)
    trader:SetOnAccept(function(_, _, item)
        local id = offerings[item.prefab]
        if controller:Set(id) then
            G.TheNet:Announce(id and ("祭坛唤醒了" .. labels[id] .. "。") or "祭坛恢复平静。")
        end
    end)

    local work = inst.components.workable
    work:SetWorkAction(G.ACTIONS.HAMMER)
    work:SetWorkLeft(6)
    work:SetOnFinishCallback(function()
        inst.components.lootdropper:DropLoot()
        inst:Remove()
    end)
end

return function(app, G, definitions)
    app:add("hooks", {
        kind = "prefab", target = "forest", side = "master",
        fn = function(world)
            world:AddComponent("fk_regimes")
            world.components.fk_regimes:Configure(definitions, function() return players(G) end)
        end,
    })
    local bank = "resurrection_stone"
    app:prefabs():new()
        :set_prefab_name("fk_altar")
        :set_info("回响祭坛", legend)
        :set_prefabs({ "resurrectionstone" })
        :set_bank(bank):set_build(bank):set_animation("idle_activate")
        :set_tags({ "structure", "trader", "alltrader" })
        :set_common_postinit(function(inst) G.MakeObstaclePhysics(inst, 1) end)
        :set_component({ "inspectable", "trader", "lootdropper", "workable" })
        :set_master_postinit(function(inst) altar(inst, G) end)
        :finish()
    app:add("placers", { name = "fk_altar_placer", bank = bank, build = bank, animation = "idle_activate" })
    local function surface() return G.TheWorld:HasTag("forest") end
    app:add("recipes", {
        name = "fk_altar", tech = "SCIENCE_ONE",
        ingredients = {
            {type = "cutstone", amount = 4}, {type = "goldnugget", amount = 2}, {type = "nightmarefuel", amount = 2},
        },
        description = "地表献宝石改天时，献燧石复原。",
        filters = { "MAGIC", "STRUCTURES" },
        config = {
            placer = "fk_altar_placer", image = "opalpreciousgem.tex", min_spacing = 3,
            testfn = surface, canbuild = surface,
        },
    })
end
