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

return function(app, kit, G, chain)
    local prism_fields = {
        { name = "hp", type = "ushortint" }, { name = "shield", type = "byte" },
        { name = "phase", type = "byte" }, { name = "rage", type = "bool" },
    }

    local opening = { at = 1, interval = 6, skills = { "pulse" } }
    local wounded = { at = .5, interval = 4, skills = { "pulse" } }
    local function pulse(inst, player, boss)
        -- 训练只削减蓄力，不伤人，也不攻击旁观玩家。
        if player.fk_buffs then player.fk_buffs:remove("charge", boss.enraged and 2 or 1) end
        G.SpawnPrefab("groundpoundring_fx").Transform:SetPosition(inst.Transform:GetWorldPosition())
    end

    local function prism_save(inst)
        return { defense = inst.fk_defense:save(), boss = inst.fk_boss:save() }
    end
    local function prism_load(inst, data)
        local shield = data.defense.shield
        assert(type(shield) == "number" and shield <= 255, "shield exceeds network field")
        kit.persistence:load_group(inst, { "fk_defense", "fk_boss" }, {
            fk_defense = data.defense, fk_boss = data.boss,
        })
        display(inst)
    end

    local prefabs = { "moonglass_rock", "groundpoundring_fx" }
    local tags = { "fk_training_prism" }
    local components = { "inspectable", "health" }
    local function common_init(inst)
        inst.fk_meter = kit.network:attach(inst, "fk_prism")
        inst.AnimState:SetLightOverride(.5)
    end
    local function server_init(inst)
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
    end

    if chain then
        app:network():new():set_id("fk_prism"):set_fields(prism_fields):finish()
        app:boss():new()
            :set_id("prism"):set_range(14):set_enrage_after(24)
            :add_phase(opening):add_phase(wounded):add_skill("pulse", pulse)
            :set_on_phase(display):set_on_enrage(display):set_on_victory(victory):finish()
        app:persistence():new()
            :set_id("fk_prism"):set_protect_load(true):set_save(prism_save):set_load(prism_load):finish()
        app:prefabs():new()
            :set_prefab_name("fk_training_prism"):set_name("共鸣晶柱")
            :set_describe("共鸣能击碎它的护盾。"):set_bank("moonglass_rock"):set_build("moonglass_rock")
            :set_animation("full"):set_prefabs(prefabs):set_tags(tags):set_components(components)
            :set_common_postinit(common_init):set_master_postinit(server_init):finish()
    else
        app:add("network", { id = "fk_prism", fields = prism_fields })
        app:add("boss", {
            id = "prism", range = 14, enrage_after = 24, phases = { opening, wounded },
            skills = { pulse = pulse }, on_phase = display, on_enrage = display, on_victory = victory,
        })
        app:add("persistence", { id = "fk_prism", protect_load = true, save = prism_save, load = prism_load })
        app:add("prefabs", {
            prefab_name = "fk_training_prism", name = "共鸣晶柱", describe = "共鸣能击碎它的护盾。",
            bank = "moonglass_rock", build = "moonglass_rock", animation = "full", prefabs = prefabs, tags = tags,
            components = components, common_postinit = common_init, master_postinit = server_init,
        })
    end
end
