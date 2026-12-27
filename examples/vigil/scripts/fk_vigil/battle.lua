local Flight = require("fk_vigil.flight")
-- 一局只绑定队长的副本控制器。成员名单在点灯时冻结，传给客户端的只有短句和数值。
local function eligible(game, run, p)
    return game.alive(p) and p.fkv.run == run and run:is_current(p.fkv.session)
        and run.members[p] and run:contains(p)
end

local function living(inst)
    return inst:IsValid() and not inst.components.health:IsDead()
end

local function announce(game, run, text)
    for _, p in ipairs(run.roster) do
        if game.alive(p) and p.fkv.run == run then game.message(p, text) end
    end
end

local function target(game, p)
    local run = p.fkv.run
    if not run or not eligible(game, run, p) then return end
    local best, limit = nil, 100
    for _, inst in ipairs(run.runtime.mobs or {}) do
        if living(inst) then
            local d = p:GetDistanceSqToInst(inst)
            if d <= limit then best, limit = inst, d end
        end
    end
    return best
end

local function skills(game)
    local declare, kit = game.declare, game.kit
    declare("effects", { id = "flash", prefab = "small_puff", offset = { 0, 1, 0 } })
    declare("combat", { id = "ember", element = "light", damage = 0 })
    declare("combat", { id = "burn", mode = "attack", damage = 16 * game.damage })
    local function can_cast(p) return target(game, p) ~= nil, "range" end
    local function strike(p, enemy, mult)
        kit.effects:play("flash", enemy)
        kit.combat:hit("ember", p, enemy, { bonus = p.fkv.power:get(), multiplier = mult })
    end
    declare("skill", {
        id = "spark", cooldown = 1.25, can_cast = can_cast,
        cast = function(p) strike(p, target(game, p), 1) end,
    })
    declare("skill", {
        id = "blaze", cooldown = 8, cost = { hunger = 4 }, can_cast = can_cast,
        cast = function(p)
            for _, mob in ipairs(p.fkv.run.runtime.mobs) do
                if living(mob) and p:GetDistanceSqToInst(mob) <= 100 then strike(p, mob, 2.25) end
            end
        end,
    })
    local function restore(p, group)
        local s = p.fkv
        local amount = 9 + (s.job:stats().healing or 0) + (s.gear:stats().healing or 0)
        for _, member in ipairs(group) do
            if game.alive(member) and p:GetDistanceSqToInst(member) <= 64 then
                member.components.health:DoDelta(amount)
                member.fkv.buffs:remove("singe")
                kit.effects:play("flash", member)
            end
        end
    end
    local function in_run(p)
        local run = p.fkv.run
        return run and eligible(game, run, p), "outside"
    end
    declare("skill", { id = "soothe", cooldown = 24, cost = { hunger = 4 }, can_cast = in_run,
        cast = function(p) restore(p, { p }) end })
    declare("skill", { id = "balm", cooldown = 14, cost = { hunger = 5 }, can_cast = in_run,
        cast = function(p)
            local run, group = p.fkv.run, {}
            for _, q in ipairs(run.roster) do
                if eligible(game, run, q) then group[#group + 1] = q end
            end
            restore(p, group)
        end })
end

local function enemies(game)
    local kit, declare, G = game.kit, game.declare, game.G
    local function filter(mob, p)
        return mob.fkv_run and mob.fkv_ticket == mob.fkv_run.ticket and eligible(game, mob.fkv_run, p)
    end
    -- 预警在目标脚下落定。用房间令牌和实际位置复核，不追踪已经躲开的玩家。
    local function warn(mob, p, strength)
        local run = mob.fkv_run
        if not p or not living(mob) or not filter(mob, p) then return false end
        local seal = G.SpawnPrefab("fkv_seal")
        if not seal then return false end
        run:track(seal)
        seal.Transform:SetPosition(p.Transform:GetWorldPosition())
        local ticket = run.ticket
        seal:DoTaskInTime(1.4, function()
            if ticket == run.ticket and living(mob) then
                kit.effects:play("flash", seal)
                for _, q in ipairs(run.roster) do
                    if ticket == run.ticket and eligible(game, run, q) and seal:GetDistanceSqToInst(q) <= 4 then
                        local mult = strength * (run.eclipse and 1.3 or 1)
                        local result = kit.combat:hit("burn", mob, q, { multiplier = mult })
                        if result and game.alive(q) then q.fkv.buffs:apply("singe", mob) end
                    end
                end
            end
            if seal:IsValid() then seal:Remove() end
        end)
        return true
    end
    local tree = { kind = "sequence", children = {
        { kind = "condition", fn = function(i, p) return p and living(i) end },
        { kind = "wait", seconds = 2.5 },
        { kind = "action", fn = function(i, p) return warn(i, p, .55) end },
    } }
    declare("ai", {
        id = "swarm", initial = "hunt", range = 32, filter = filter, states = { hunt = { tree = tree } },
        candidates = function(mob) return mob.fkv_run.roster end,
    })
    local function volley(mob)
        for _, p in ipairs(mob.fkv_run.roster) do warn(mob, p, .85) end
    end
    declare("boss", {
        id = "sovereign", auto_target = true, can_target = filter, range = 32,
        enrage_after = 65, enrage_multiplier = .75,
        phases = {
            { at = 1, interval = 4, skills = { "flare" } },
            { at = .65, interval = 3.5, skills = { "volley", "flare" } },
            { at = .3, interval = 2.75, skills = { "volley", "drain", "flare" } },
        },
        skills = {
            flare = function(i, p) warn(i, p, 1.25) end,
            volley = volley,
            drain = function(i, p)
                Flight.hold(i, G.GetTime()+1.6)
                announce(game, i.fkv_run, "夺光！远离蛾后六步")
                i:DoTaskInTime(1.6, function()
                    if living(i) and filter(i, p) and i:GetDistanceSqToInst(p) <= 36 then
                        i.components.health:DoDelta(45)
                        p.components.sanity:DoDelta(-7)
                        kit.effects:play("flash", i)
                    end
                end)
            end,
        },
        on_phase = function(i, n)
            i.AnimState:SetMultColour(1, n == 2 and .8 or .52, .6, 1)
            announce(game, i.fkv_run, n == 2 and "连袭 · 侧移避开两次俯冲" or "残昼 · 当心折返与夺光")
        end,
        on_enrage = function(i) announce(game, i.fkv_run, "蛾后狂怒 · 灼印加速") end,
    })
end

local function locate(G, tower, angle, radius)
    local x, _, z = tower.Transform:GetWorldPosition()
    for k = 0, 11 do
        local a = angle + k * math.pi / 6
        local tx, tz = x + math.cos(a) * radius, z + math.sin(a) * radius
        if G.TheWorld.Map:IsPassableAtPoint(tx, 0, tz) and not G.TheWorld.Map:IsOceanAtPoint(tx, 0, tz)
            and not G.TheWorld.Map:IsGroundTargetBlocked({ x = tx, y = 0, z = tz }) then
            return tx, tz
        end
    end
end

local function rooms(game)
    local G, kit = game.G, game.kit
    local function advance(run)
        if run.runtime.pending then return end
        local ticket = run.ticket
        run.runtime.pending = true
        run.inst:DoTaskInTime(0, function()
            if ticket == run.ticket then run:trigger("clear", nil, ticket) end
        end)
    end
    local function fight(_, run)
        local boss = run.index == 3
        if not boss then
            for _, p in ipairs(run.roster) do p.fkv.session = run.session end
        end
        local count = boss and 1 or 1 + #run.roster + (run.eclipse and 1 or 0)
        local rt, ticket = run.runtime, run.ticket
        rt.mobs, rt.left = {}, count
        for k = 1, count do
            local x, z = locate(G, run.tower, k * 2 * math.pi / count, 4.5)
            if not x then return false end
            local mob = G.SpawnPrefab(boss and "fkv_queen" or "fkv_grub")
            if not mob then return false end
            run:track(mob)
            mob.fkv_anchor = { x = x, z = z }
            mob.Physics:Teleport(x, 0, z)
            mob.fkv_run, mob.fkv_ticket, rt.mobs[k] = run, ticket, mob
            local agent
            if boss then
                local hp = 720 + 420 * (#run.roster - 1)
                mob.components.health:SetMaxHealth(run.eclipse and hp * 1.5 or hp)
                rt.boss = kit.boss:attach(mob, "sovereign")
                rt.boss:add_threat(run.inst, 1)
            else
                agent = kit.ai:attach(mob, "swarm")
            end
            Flight.start(G, mob, agent, k, count)
            mob:ListenForEvent("death", function()
                if ticket ~= run.ticket or mob.fkv_dead then return end
                mob.fkv_dead = true
                rt.left = rt.left - 1
                Flight.die(G, mob)
                if rt.left == 0 then advance(run) end
            end)
        end
        announce(game, run, boss and "吞昼蛾后 · 走出红圈" or "扑火蛾来袭 · 普攻或引火")
    end
    local function collect(_, run)
        local rt = run.runtime
        rt.wicks, rt.left = {}, run.eclipse and 5 or 3
        for i = 1, rt.left do
            local x, z = locate(G, run.tower, i * 2 * math.pi / rt.left, 6)
            if not x then return false end
            local wick = G.SpawnPrefab("fkv_wick")
            if not wick then return false end
            run:track(wick)
            wick.Transform:SetPosition(x, 0, z)
            rt.wicks[i] = wick
        end
        announce(game, run, "灯芯四散 · 走近橙色灯芯")
    end
    local function tick(_, run)
        if not run.tower:IsValid() then return false end
        local rt = run.runtime
        if rt.mobs then
            for _, mob in ipairs(rt.mobs) do
                if not mob.fkv_dead then
                    if not mob:IsValid() then return false end
                    Flight.tick(G, run, mob, function(q)
                        if mob.fkv_ticket == run.ticket and eligible(game, run, q) then
                            kit.combat:hit("burn", mob, q, { multiplier = run.eclipse and 1.3 or 1 })
                            kit.effects:play("flash", q)
                        end
                    end)
                end
            end
        else
            for k, wick in pairs(rt.wicks) do
                if not wick:IsValid() then return false end
                for _, p in ipairs(run.roster) do
                    if eligible(game, run, p) and p:GetDistanceSqToInst(wick) <= 4 then
                        rt.wicks[k], rt.left = nil, rt.left - 1
                        kit.effects:play("flash", wick)
                        wick:Remove()
                        p.components.sanity:DoDelta(3)
                        if rt.left == 0 then advance(run) end
                        break
                    end
                end
            end
        end
    end
    local function room(id, limit, enter)
        return { id = id, limit = limit, enter = enter, trigger = "clear", tick = tick,
            accept = function(_, run) return run.tower:IsValid() and run.runtime.left == 0 end }
    end
    return { room("swarm", 90, fight), room("wicks", 45, collect), room("queen", 120, fight) }
end

return function(game)
    local declare, kit = game.declare, game.kit
    skills(game)
    enemies(game)

    local function settle(p, run, won)
        if not game.alive(p) then return end
        if not won or not run:contains(p) then
            game.message(p, "灯火散了 · 可回塔再战")
            return
        end
        local loot = { "fkv_heart", "fkv_silk", "fkv_silk" }
        if run.eclipse then loot[4], loot[5], loot[6] = "fkv_heart", "fkv_silk", "fkv_silk" end
        local s = p.fkv
        assert(s.rewards:enqueue(s.wins + 1, loot))
        s.wins = s.wins + 1
        p:PushEvent("fkv_won")
        local paid, reason = s.rewards:retry()
        if reason == "error" then print("[fk_vigil] reward delivery deferred") end
        game.message(p, paid and "天光归来！琉璃心与翅脉丝已到手" or "战利品待补领 · 腾出背包后点交委托")
    end

    function game.finish(run, won)
        if not run.tower then return end
        -- 先解除所有占用，不让任何一人的事件、物品或界面回调阻断其他人退出。
        if run.tower.fkv_run == run then run.tower.fkv_run = nil end
        local participants = {}
        for _, p in ipairs(run.roster) do
            if p.fkv and p.fkv.run == run then
                p.fkv.run, p.fkv.session = nil, nil
                participants[#participants + 1] = p
            end
        end
        run.roster, run.tower, run.members = nil, nil, nil
        local first
        for _, p in ipairs(participants) do
            local ok, err = pcall(settle, p, run, won)
            if not ok and not first then first = err end
        end
        if first then error(first, 0) end
    end
    declare("dungeon", {
        id = "vigil", radius = 16, repeatable = true, rooms = rooms(game),
        on_fail = function(_, run) game.finish(run, false) end,
        reward = function(_, run) game.finish(run, true) end,
    })
    function game.start(p, tower, eclipse)
        local party = kit.party:get("keepers")
        local leader = party:leader(p)
        if p.fkv.run or tower.fkv_run or leader and leader ~= p then return false, "需要空闲灯塔和队长" end
        local state = tower.fk_regime_state
        local cost = eclipse and 180 or 60
        if eclipse and p.fkv.wins < 1 then return false, "先完成一次普通守夜" end
        if not state or state.left < cost then return false, "请先添粉，需 " .. cost .. " 秒灯油" end
        local run = p.fkv.trial
        run.eclipse = eclipse
        run.roster, run.tower, tower.fkv_run = { p }, tower, run
        for _, q in ipairs(party:members(p)) do
            if q ~= p and game.alive(q) and q.fkv.ready and not q.fkv.run and q:GetDistanceSqToInst(tower) <= 64 then
                run.roster[#run.roster + 1] = q
            end
        end
        run.members = {}
        for _, q in ipairs(run.roster) do
            run.members[q] = true
            q.fkv.run, q.fkv.ready = run, false
        end
        local ok, entered = pcall(run.enter, run)
        if not ok then
            pcall(game.finish, run, false)
            error(entered, 0)
        end
        if not entered then
            game.finish(run, false)
            return false, "灯塔周围需要空地"
        end
        state.left = state.left - cost
        return true, "守夜开始"
    end
end
