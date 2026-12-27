local function alive(p)
    return p and p:IsValid() and p:HasTag("player") and not p:HasTag("playerghost")
        and not p:HasTag("INLIMBO") and p.components.health and not p.components.health:IsDead()
end

local reasons = {
    cooldown = "共鸣还在冷却。",
    hunger = "需要至少 1 点饥饿值。",
    disabled = "共鸣已停用。",
    denied = "请靠近可攻击的晶柱。",
}

local function training(G, player)
    local x, _, z = player.Transform:GetWorldPosition()
    local nearby = G.TheSim:FindEntities(x, 0, z, 14, { "fk_training_prism" })
    if nearby[1] then
        local ok, reason = player.fk_skills:cast("resonate", nearby[1])
        if not ok and player.components.talker then
            player.components.talker:Say(reasons[reason] or "暂时无法共鸣。")
        end
        return
    end
    if not player.fk_skills:cast("summon") and player.components.talker then
        player.components.talker:Say("请等候冷却，或换一处开阔的陆地。")
    end
end

return function(app, kit, G, chain)
    local player_fields = {
        { name = "charge", type = "byte" }, { name = "wins", type = "ushortint" },
    }

    local function on_change(inst, stacks, _, reason)
        if reason == "clear" and inst.fk_buffs:stacks("charge") > 0 then return end
        if reason ~= "detach" and inst:IsValid() then inst.fk_readout:set("charge", stacks) end
    end

    if chain then
        app:network():new():set_id("fk_trainee"):set_fields(player_fields):finish()
        app:buff():new()
            :set_id("charge"):set_max_stacks(3):set_duration(10):set_remove_on_death(true)
            :set_on_change(on_change):finish()
        app:combat():new()
            :set_id("blast"):set_damage(40):set_element("arcane"):set_penetration(.5)
            :set_crit_chance(.2):set_crit_multiplier(1.5):finish()
    else
        app:add("network", { id = "fk_trainee", fields = player_fields })
        app:add("buff", {
            id = "charge", max_stacks = 3, duration = 10, remove_on_death = true, on_change = on_change,
        })
        app:add("combat", {
            id = "blast", damage = 40, element = "arcane", penetration = .5, crit_chance = .2,
            crit_multiplier = 1.5,
        })
    end

    local function summon_can_cast(inst)
        local x, _, z = inst.Transform:GetWorldPosition()
        return G.TheWorld.Map:IsAboveGroundAtPoint(x + 4, 0, z)
            and G.TheWorld.Map:IsPassableAtPoint(x + 4, 0, z)
            and not G.TheWorld.Map:GetPlatformAtPoint(x + 4, 0, z)
    end
    local function summon_cast(inst)
        local x, _, z = inst.Transform:GetWorldPosition()
        local target = G.SpawnPrefab("fk_training_prism")
        target.Transform:SetPosition(x + 4, 0, z)
        target.fk_boss:add_threat(inst, 1)
    end

    local function momentum_cast(inst) inst.fk_buffs:apply("charge", inst) end

    local resonate_cost = { hunger = 1 }
    local function resonate_can_cast(inst, target)
        return target and target:IsValid() and target.prefab == "fk_training_prism"
            and target.fk_slot and not target.fk_slot.blocked
            and inst:GetDistanceSqToInst(target) <= 196 and not target.components.health:IsDead()
    end
    local function resonate_cast(inst, target)
        local bonus = inst.fk_buffs:stacks("charge") * 12
        local hit = kit.combat:hit("blast", inst, target, { bonus = bonus })
        if hit then
            inst:PushEvent("fk_training_hit", { target = target })
            if target.components.health:IsDead() then
                local count = math.min(65535, inst.fk_readout:get("wins") + 1)
                inst.fk_readout:set("wins", count)
            end
        end
    end

    if chain then
        app:skill():new()
            :set_id("summon"):set_cooldown(12):set_can_cast(summon_can_cast):set_cast(summon_cast)
            :finish()
        app:skill():new():set_id("momentum"):set_event("fk_training_hit"):set_cast(momentum_cast):finish()
        app:skill():new()
            :set_id("resonate"):set_cooldown(1.5):add_cost("hunger", resonate_cost.hunger)
            :set_can_cast(resonate_can_cast):set_cast(resonate_cast):finish()
    else
        app:add_many("skill", {
            { id = "summon", cooldown = 12, can_cast = summon_can_cast, cast = summon_cast },
            { id = "momentum", event = "fk_training_hit", cast = momentum_cast },
            { id = "resonate", cooldown = 1.5, cost = resonate_cost,
                can_cast = resonate_can_cast, cast = resonate_cast },
        })
    end

    local player_migrations = { [1] = function(data)
        if data.wins == nil then data.wins = 0 end
        return data
    end }
    local function player_save(inst)
        return { wins = inst.fk_readout:get("wins"), buffs = inst.fk_buffs:save(), skills = inst.fk_skills:save() }
    end
    local function player_load(inst, data)
        local wins = data.wins
        assert(type(wins) == "number" and wins >= 0 and wins <= 65535 and wins % 1 == 0, "invalid wins")
        kit.persistence:load_group(inst, { "fk_buffs", "fk_skills" }, {
            fk_buffs = data.buffs, fk_skills = data.skills,
        })
        inst.fk_readout:set("wins", wins)
    end

    local function player_callback(inst)
        inst.fk_readout = kit.network:attach(inst, "fk_trainee")
        if not G.TheWorld.ismastersim then return end
        inst.fk_buffs = kit.buff:attach(inst)
        inst.fk_skills = kit.skill:attach(inst)
        inst.fk_slot = kit.persistence:attach(inst, "fk_trainee")
    end

    local function rpc_guard(p, ...)
        return select("#", ...) == 0 and alive(p) and p.fk_skills and p.fk_slot and not p.fk_slot.blocked
            and G.GetTime() >= (p.fk_next or 0)
    end
    local function rpc_callback(player)
        player.fk_next = G.GetTime() + .25
        training(G, player)
    end

    if chain then
        app:persistence():new()
            :set_id("fk_trainee"):set_version(2):set_migrations(player_migrations)
            :set_protect_load(true):set_save(player_save):set_load(player_load):finish()
        app:hooks():new():set_kind("player"):set_fn(player_callback):finish()
        app:rpc():new():set_to("server"):set_name("train"):set_guard(rpc_guard):set_fn(rpc_callback):finish()
    else
        app:add("persistence", {
            id = "fk_trainee", version = 2, migrations = player_migrations, protect_load = true,
            save = player_save, load = player_load,
        })
        app:add("hooks", { kind = "player", fn = player_callback })
        app:add("rpc", { to = "server", name = "train", guard = rpc_guard, fn = rpc_callback })
    end
end
