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

return function(app, kit, G)
    app:add("network", { id = "fk_trainee", fields = {
        { name = "charge", type = "byte" }, { name = "wins", type = "ushortint" },
    } })
    app:add("buff", {
        id = "charge", max_stacks = 3, duration = 10, remove_on_death = true,
        on_change = function(inst, stacks, _, reason)
            if reason ~= "detach" and inst:IsValid() then inst.fk_readout:set("charge", stacks) end
        end,
    })
    app:add("combat", {
        id = "blast", damage = 40, element = "arcane", penetration = .5,
        crit_chance = .2, crit_multiplier = 1.5,
    })
    app:add("skill", {
        id = "summon", cooldown = 12,
        can_cast = function(inst)
            local x, _, z = inst.Transform:GetWorldPosition()
            return G.TheWorld.Map:IsAboveGroundAtPoint(x + 4, 0, z)
                and G.TheWorld.Map:IsPassableAtPoint(x + 4, 0, z)
                and not G.TheWorld.Map:GetPlatformAtPoint(x + 4, 0, z)
        end,
        cast = function(inst)
            local x, _, z = inst.Transform:GetWorldPosition()
            local target = G.SpawnPrefab("fk_training_prism")
            target.Transform:SetPosition(x + 4, 0, z)
            target.fk_boss:add_threat(inst, 1)
        end,
    })
    app:add("skill", {
        id = "momentum", event = "fk_training_hit",
        cast = function(inst) inst.fk_buffs:apply("charge", inst) end,
    })
    app:add("skill", {
        id = "resonate", cooldown = 1.5, cost = { hunger = 1 },
        can_cast = function(inst, target)
            return target and target:IsValid() and target.prefab == "fk_training_prism"
                and inst:GetDistanceSqToInst(target) <= 196 and not target.components.health:IsDead()
        end,
        cast = function(inst, target)
            local bonus = inst.fk_buffs:stacks("charge") * 12
            local hit = kit.combat:hit("blast", inst, target, { bonus = bonus })
            if hit then
                inst:PushEvent("fk_training_hit", { target = target })
                if target.components.health:IsDead() then
                    local count = math.min(65535, inst.fk_readout:get("wins") + 1)
                    inst.fk_readout:set("wins", count)
                end
            end
        end,
    })
    app:add("persistence", {
        id = "fk_trainee", version = 2,
        migrations = { [1] = function(data) data.wins = data.wins or 0 return data end },
        save = function(inst)
            return { wins = inst.fk_readout:get("wins"), buffs = inst.fk_buffs:save(), skills = inst.fk_skills:save() }
        end,
        load = function(inst, data)
            inst.fk_readout:set("wins", data.wins)
            inst.fk_buffs:load(data.buffs)
            inst.fk_skills:load(data.skills)
        end,
    })
    app:add("hooks", {
        kind = "player", fn = function(inst)
            inst.fk_readout = kit.network:attach(inst, "fk_trainee")
            if not G.TheWorld.ismastersim then return end
            inst.fk_buffs = kit.buff:attach(inst)
            inst.fk_skills = kit.skill:attach(inst)
            inst.fk_slot = kit.persistence:attach(inst, "fk_trainee")
        end,
    })
    app:add("rpc", {
        to = "server", name = "train",
        guard = function(p, ...)
            return select("#", ...) == 0 and alive(p) and p.fk_skills and G.GetTime() >= (p.fk_next or 0)
        end,
        fn = function(player)
            player.fk_next = G.GetTime() + .25
            training(G, player)
        end,
    })
end
