local function display(inst)
    local combat, boss = inst.fk_defense, inst.fk_boss
    local health = inst.components.health
    inst.fk_meter:set("hp", math.max(0, math.ceil(health.currenthealth)))
    inst.fk_meter:set("shield", math.ceil(combat:shield()))
    inst.fk_meter:set("phase", boss.phase)
    inst.fk_meter:set("rage", boss.enraged)
    if boss.enraged then
        inst.AnimState:SetMultColour(1, .25, .2, 1)
    elseif boss.phase == 2 then
        inst.AnimState:SetMultColour(1, .65, .15, 1)
    else
        inst.AnimState:SetMultColour(.3, .85, 1, 1)
    end
end

local function victory(inst)
    inst.persists = false
    inst:DoTaskInTime(0, function(target) target:Remove() end)
end

return function(app, kit, G)
    app:add("network", { id = "fk_prism", fields = {
        { name = "hp", type = "ushortint" }, { name = "shield", type = "byte" },
        { name = "phase", type = "byte" }, { name = "rage", type = "bool" },
    } })
    app:add("boss", {
        id = "prism", range = 14, enrage_after = 24,
        phases = {
            { at = 1, interval = 6, skills = { "pulse" } },
            { at = .5, interval = 4, skills = { "pulse" } },
        },
        skills = {
            pulse = function(inst, player, boss)
                -- 训练只削减蓄力，不伤人，也不攻击旁观玩家。
                if player.fk_buffs then player.fk_buffs:remove("charge", boss.enraged and 2 or 1) end
                G.SpawnPrefab("groundpoundring_fx").Transform:SetPosition(inst.Transform:GetWorldPosition())
            end,
        },
        on_phase = function(inst) display(inst) end,
        on_enrage = function(inst) display(inst) end,
        on_victory = victory,
    })
    app:add("persistence", {
        id = "fk_prism",
        save = function(inst)
            return { defense = inst.fk_defense:save(), boss = inst.fk_boss:save() }
        end,
        load = function(inst, data)
            inst.fk_defense:load(data.defense)
            inst.fk_boss:load(data.boss)
            display(inst)
        end,
    })
    app:add("prefabs", {
        prefab_name = "fk_training_prism", name = "共鸣晶柱", describe = "共鸣能击碎它的护盾。",
        banks = "moonglass_rock", build = "moonglass_rock", animation = "full",
        prefabs = { "moonglass_rock", "groundpoundring_fx" }, tags = { "fk_training_prism" },
        component = { "inspectable", "health" },
        common_postinit = function(inst)
            inst.fk_meter = kit.network:attach(inst, "fk_prism")
            inst.AnimState:SetLightOverride(.5)
        end,
        master_postinit = function(inst)
            inst.components.health:SetMaxHealth(300)
            inst.components.health.nofadeout = true
            inst.fk_defense = kit.combat:attach(inst)
            inst.fk_defense:set_armor(.2)
            inst.fk_defense:set_resistance("arcane", .1)
            inst.fk_defense:set_shield(40)
            inst.fk_boss = kit.boss:attach(inst, "prism")
            inst.fk_slot = kit.persistence:attach(inst, "fk_prism")
            inst:ListenForEvent("mdst_damage", display)
            display(inst)
        end,
    })
end
