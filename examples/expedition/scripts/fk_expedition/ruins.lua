-- 挑战只有一个拥有者。守卫使用原版动画，独立血量，无碰撞、掉落或原生仇恨。
local function create_guard(app, chain)
    local prefabs = { "knight", "bishop" }
    local tags = { "notarget", "NOBLOCK", "NOCLICK" }
    local components = { "health" }
    local function common_init(inst)
        inst.Transform:SetFourFaced()
        inst.AnimState:SetLightOverride(.6)
    end
    local function server_init(inst)
        inst.persists = false
        inst.components.health.nofadeout = true
    end

    if chain then
        app:prefabs():new()
            :set_prefab_name("fk_ruin_guard"):set_name("星火守卫")
            :set_describe("金光亮起时防御会变强。"):set_bank("knight"):set_build("knight_build")
            :set_animation("idle_loop", true):set_prefabs(prefabs):set_tags(tags):set_components(components)
            :set_common_postinit(common_init):set_master_postinit(server_init):finish()
    else
        app:add("prefabs", {
            prefab_name = "fk_ruin_guard", name = "星火守卫", describe = "金光亮起时防御会变强。",
            bank = "knight", build = "knight_build", animation = "idle_loop", loop = true, prefabs = prefabs,
            tags = tags, components = components, common_postinit = common_init, master_postinit = server_init,
        })
    end

end

local function posture(inst, ward)
    inst.fk_defense:set_armor(ward and .65 or 0)
    if ward then
        inst.AnimState:SetMultColour(1, .8, .1, 1)
        inst.AnimState:SetAddColour(.63, .37, .01, 0)
        inst.AnimState:PlayAnimation("taunt")
        inst.AnimState:PushAnimation("idle_loop", true)
    else
        inst.AnimState:SetMultColour(.35, .8, 1, 1)
        inst.AnimState:SetAddColour(.02, .21, .44, 0)
    end
end

local function watch(inst, target)
    if not target then return false end
    local x, _, z = target.Transform:GetWorldPosition()
    inst:FacePoint(x, 0, z)
    return true
end

local function behavior(app, chain)
    local function candidates(inst) return { inst.fk_owner } end
    local states = {
        watch = {
            enter = function(inst) posture(inst, false) end,
            tree = { kind = "sequence", children = {
                { kind = "action", fn = watch },
                { kind = "wait", seconds = 3 },
                { kind = "transition", to = "ward" },
            } },
        },
        ward = {
            enter = function(inst) posture(inst, true) end,
            tree = { kind = "sequence", children = {
                { kind = "wait", seconds = 1.25 },
                { kind = "transition", to = "watch" },
            } },
        },
    }

    if chain then
        app:ai():new()
            :set_id("fk_watch"):set_range(18):set_initial("watch"):set_candidates(candidates)
            :set_states(states):finish()
    else
        app:add("ai", {
            id = "fk_watch", range = 18, initial = "watch", candidates = candidates, states = states,
        })
    end

end

local function spawn_point(G, run)
    local map = G.TheWorld.Map
    for i = 0, 7 do
        local angle = (i + (run.index - 1) * 4) * math.pi / 4
        local x, z = run.x + 4 * math.cos(angle), run.z + 4 * math.sin(angle)
        if map:IsAboveGroundAtPoint(x, 0, z) and map:IsPassableAtPoint(x, 0, z)
            and not map:GetPlatformAtPoint(x, 0, z)
            and #G.TheSim:FindEntities(x, 0, z, 1.5, nil, { "INLIMBO" }, { "structure", "fk_ruin_guard" }) == 0 then
            return x, z
        end
    end
end

local function room(G, kit, id, max_hp)
    return {
        id = id, limit = 45,
        enter = function(player, run, resume)
            local x, z = spawn_point(G, run)
            if not x then return false end
            local guard = run:track(G.SpawnPrefab("fk_ruin_guard"))
            run.runtime.guard = guard
            guard.Transform:SetPosition(x, 0, z)
            if id == "bishop" then
                guard.AnimState:SetBank("bishop")
                guard.AnimState:SetBuild("bishop_build")
                guard.AnimState:PlayAnimation("idle_loop", true)
            end
            local health = guard.components.health
            health:SetMaxHealth(max_hp)
            local hp = run.data.hp
            if resume then
                if type(hp) ~= "number" or hp <= 0 or hp > max_hp then return false end
                health:SetPercent(hp / max_hp)
            end
            run.data.hp = health.currenthealth
            guard.fk_owner = player
            guard.fk_defense = kit.combat:attach(guard)
            guard.fk_agent = kit.ai:attach(guard, "fk_watch")
        end,
        tick = function(_, run)
            local guard = run.runtime.guard
            return guard:IsValid() and not guard.components.health:IsDead()
        end,
        accept = function(_, run, guard)
            return guard == run.runtime.guard and guard:IsValid() and guard.components.health:IsDead()
        end,
    }
end

local function enterable(G, player)
    local world = G.TheWorld
    local x, _, z = player.Transform:GetWorldPosition()
    return world:HasTag("forest") and world.Map:IsAboveGroundAtPoint(x, 0, z)
        and not world.Map:GetPlatformAtPoint(x, 0, z)
end

return function(app, kit, G, chain)
    create_guard(app, chain)
    behavior(app, chain)
    local function owns_guard(player, target) return target.fk_owner == player end

    local function dungeon_can_enter(player) return enterable(G, player) end
    local dungeon_rooms = { room(G, kit, "knight", 80), room(G, kit, "bishop", 120) }
    local function dungeon_reward(player) player:PushEvent("fk_cleared") end

    if chain then
        app:combat():new():set_id("fk_ruin_strike"):set_damage(32):set_element("spark"):set_guard(owns_guard):finish()
        app:dungeon():new()
            :set_id("fk_ruins"):set_repeatable(true):set_radius(12):set_can_enter(dungeon_can_enter)
            :set_rooms(dungeon_rooms):set_reward(dungeon_reward):finish()
    else
        app:add("combat", { id = "fk_ruin_strike", damage = 32, element = "spark", guard = owns_guard })
        app:add("dungeon", {
            id = "fk_ruins", repeatable = true, radius = 12, can_enter = dungeon_can_enter, rooms = dungeon_rooms,
            reward = dungeon_reward,
        })
    end

    local function session(player)
        if not player.fk_ruins then player.fk_ruins = kit.dungeon:attach(player, "fk_ruins") end
        return player.fk_ruins
    end

    local actions = {}
    function actions.enter(player)
        local ok, reason = session(player):enter()
        if ok then return true, "击败两室守卫，金色时防御更强" end
        if reason == "active" then return false, "挑战已开始" end
        return false, "请在地表开阔处进入"
    end

    function actions.leave(player)
        local ok = session(player):leave()
        return ok, ok and "已退出，下次从第一室开始" or "当前没有挑战"
    end

    function actions.strike(player)
        local run = session(player)
        if run.state ~= "active" then return false, "请先进入遗迹" end
        if not run:contains(player) or run:remaining() == 0 then
            run:fail("expired")
            return false, "挑战已结束"
        end
        local now = G.GetTime()
        if now < (run.next_hit or 0) then return false, "攻击冷却中" end
        local guard = run.runtime.guard
        local previous = math.ceil(run.data.hp)
        local result = kit.combat:hit("fk_ruin_strike", player, guard, { bonus = player.fk_power or 0 })
        if not result then return false, "守卫暂时无法被击中" end
        run.next_hit = now + .6
        run.data.hp = guard.components.health.currenthealth
        if run.data.hp > 0 then
            guard.AnimState:PlayAnimation("hit")
            guard.AnimState:PushAnimation("idle_loop", true)
            return true, "命中 " .. (previous - math.ceil(run.data.hp))
        end
        local ok, reason = run:trigger(run.config.rooms[run.index].id, guard, run.ticket)
        if not ok then return false, "下一室无法开启，请换个位置" end
        return true, reason == "won" and "遗迹已通关" or "第二室开启"
    end

    function actions.status(player)
        local run = session(player)
        if run.state == "active" then
            local guard = run.runtime.guard
            local stance = guard.fk_agent.state == "ward" and "防御" or "警戒"
            return ("%d/2室 · %s %d血 · %d秒"):format(run.index, stance,
                math.ceil(run.data.hp), math.ceil(run:remaining()))
        end
        if run.state == "paused" then return "点击进入继续上次挑战" end
        if run.state == "won" then return "已通关，可再次挑战" end
        if run.state == "failed" then return "已结束，可重新挑战" end
        return "尚未进入遗迹"
    end

    function actions.save(player) return session(player):save() end
    function actions.load(player, data) return session(player):load(data) end
    return actions
end
