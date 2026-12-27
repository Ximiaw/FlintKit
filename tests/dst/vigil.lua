-- 仅放入独立的离线测试副本。在空服控制台调用 require("fk_vigil.probe")(_G)。
local function verify(G, spawned)
    local portal
    for _, i in pairs(G.Ents) do if i.prefab == "multiplayer_portal" then portal = i break end end
    local x, _, z = assert(portal).Transform:GetWorldPosition()
    local function spawn(id, dx)
        local i = assert(G.SpawnPrefab(id), id)
        spawned[#spawned + 1] = i
        i.persists = false
        if i.Physics then i.Physics:Teleport(x + dx, 0, z) else i.Transform:SetPosition(x + dx, 0, z) end
        return i
    end
    local p, q, tower = spawn("wilson", 1), spawn("willow", 2), spawn("fkv_tower", 3)
    local act = assert(G.GetModRPCHandler("fk_vigil", "act"))
    local pick = assert(G.GetModRPCHandler("fk_vigil", "choose"))
    local function command(actor, key)
        coroutine.yield(.3)
        local ok = act(actor, key, actor.fkv_net:get("token"))
        assert(ok, key .. " " .. actor.fkv_net:get("hint"))
    end
    local function choose(index)
        coroutine.yield(.3)
        local rev = tonumber(p.fkv_net:get("menu"):match("^%d+"))
        assert(pick(p, index, rev), p.fkv_net:get("menu") .. p.fkv_net:get("hint"))
        assert(not pick(p, index, rev))
    end
    local function talk()
        assert(G.ACTIONS.FKV_LIGHT.fn({ doer = p, target = tower }))
    end
    coroutine.yield(.5)
    local flower = spawn("fkv_flower", 1)
    flower.components.pickable:Pick(p)
    assert(p.components.inventory:Has("fkv_pollen", 2))
    local cook = require("cooking").CalculateRecipe
    assert(cook("cookpot", { "fkv_pollen", "fkv_pollen", "berries", "berries" }) == "fkv_pie")
    assert(cook("cookpot", { "fkv_pollen", "meat", "carrot", "ice" }) == "fkv_soup")
    spawn("fkv_cocoon", -3)
    local wrap = spawn("fkv_wrap", -1)
    p.components.health:DoDelta(-40)
    p.fkv.buffs:apply("singe", p)
    assert(wrap.components.healer:Heal(p, q) and p.fkv.buffs:stacks("singe") == 0)
    print("[Vigil] Cooking, cocoon and bandage OK")
    talk()
    choose(1)
    choose(2)
    assert(tower.fk_regime == "warm")
    command(p, "claim")
    command(p, "buy")
    command(p, "improve")
    command(p, "warden")
    assert(p.fkv.shop:balance() == 2 and p.fkv.power:get() == 47)
    local saved = p.fkv.slot:save()
    local copy = spawn("wilson", -2)
    local rejected = p.fkv.slot:save()
    rejected.data.gather = {}
    assert(not copy.fkv.slot:load(rejected) and copy.fkv.slot:save() == rejected)
    assert(copy.fkv.shop:balance() == 0 and copy.fkv.power:get() == 34)
    assert(copy.fkv.slot:load(saved) and copy.fkv.power:get() == 47)
    print("[Vigil] Rejected group preserved old state, valid retry OK")
    print("[Vigil] Garden, tower, profession, inventory, save OK")
    local staff = spawn("fkv_staff", 1)
    p.components.inventory:Equip(staff)
    assert(p.fkv.power:get() == 57)
    p.components.inventory:Unequip(G.EQUIPSLOTS.HANDS)
    assert(p.fkv.power:get() == 47)
    local pie = spawn("fkv_pie", 1)
    assert(p.components.eater:Eat(pie) and p.fkv.power:get() == 59)
    local soup = spawn("fkv_soup", 1)
    assert(p.components.eater:Eat(soup))
    command(p, "create")
    command(p, "invite")
    command(q, "accept")
    command(q, "ready")
    -- 只在隔离空服内注入一次异常。还原原回调后复用原队伍和灯塔。
    local room = p.fkv.trial.config.rooms[1]
    local enter, first = room.enter
    room.enter = function(owner, trial)
        enter(owner, trial)
        first = trial.runtime.mobs[1]
        error("test interrupted spawn")
    end
    talk()
    choose(3)
    coroutine.yield(.3)
    local ok, err = pcall(pick, p, 1, tonumber(p.fkv_net:get("menu"):match("^%d+")))
    room.enter = enter
    assert(not ok and tostring(err):find("test interrupted spawn") and not first:IsValid())
    assert(not p.fkv.run and not q.fkv.run and not tower.fkv_run)
    print("[Vigil] Interrupted room released party and tower OK")
    command(q, "ready")
    talk()
    choose(3)
    choose(1)
    local run = p.fkv.run
    assert(run and q.fkv.run == run and #run.roster == 2 and run.runtime.left == 3)
    local scout = run.runtime.mobs[1]
    -- 空服没有真实玩家激活附近物理。仅在本脚本唤醒待观测实体。
    for _, mob in ipairs(run.runtime.mobs) do mob.entity:SetCanSleep(false) end
    local sx, _, sz = scout.Transform:GetWorldPosition()
    coroutine.yield(2.5)
    local nx, _, nz = scout.Transform:GetWorldPosition()
    assert((sx-nx)^2 + (sz-nz)^2 > .25, "swarm stationary")
    coroutine.yield(2.1)
    print("[Vigil] AI", p.components.health.currenthealth, q.components.health.currenthealth)
    command(p, "special")
    for _ = 1, 6 do
        coroutine.yield(1.4)
        if run.index ~= 1 then break end
        command(p, "spark")
    end
    assert(run.index == 2)
    for i = 1, 3 do
        local wick = run.runtime.wicks[i]
        if wick then
            q.Physics:Teleport(wick.Transform:GetWorldPosition())
            coroutine.yield(.6)
        end
    end
    assert(run.index == 3, "wicks")
    print("[Vigil] Team, swarm and wicks OK")
    q.Physics:Teleport(x+2, 0, z)
    local inv = q.components.inventory
    local give = inv.GiveItem
    function inv:GiveItem(item, ...)
        if item.prefab == "fkv_silk" then error("test interrupted payout") end
        return give(self, item, ...)
    end
    for _ = 1, 20 do
        if not p.fkv.run then break end
        command(p, "spark")
        if p.fkv.run then command(q, "spark") end
        coroutine.yield(1)
    end
    assert(run.state == "won" and not q.fkv.run and not tower.fkv_run)
    inv.GiveItem = give
    assert(inv:Has("fkv_heart", 1) and not inv:Has("fkv_silk", 1) and q.fkv.rewards:pending_count() == 2)
    for _, member in ipairs({ p, q }) do
        assert(member.fkv.wins == 1 and member.components.inventory:Has("fkv_heart", 1))
        command(member, "claim")
        assert(member.components.inventory:Has("fkv_silk", 2) and not member.components.inventory:Has("fkv_silk", 3))
        assert(not member.components.inventory:Has("fkv_heart", 2) and member.fkv.rewards:status(1) == "paid")
    end
    print("[Vigil] Queen and shared loot OK")
    talk()
    choose(1)
    choose(3)
    choose(2)
    assert(run.eclipse and run.runtime.left == 3)
    coroutine.yield(.3)
    assert(not act(q, "spark", q.fkv_net:get("token")) and #run.roster == 1)
    print("[Vigil] Partial payout recovered, previous participant rejected OK")
    for _, mob in ipairs(run.runtime.mobs) do mob.components.health:DoDelta(-1000) end
    coroutine.yield(.5)
    for i = 1, 5 do
        local wick = run.runtime.wicks[i]
        if wick then
            p.Physics:Teleport(wick.Transform:GetWorldPosition())
            coroutine.yield(.55)
        end
    end
    assert(run.index == 3)
    local queen = run.runtime.mobs[1]
    queen.entity:SetCanSleep(false)
    queen.Physics:Teleport(x+60, 0, z+40)
    coroutine.yield(.4)
    assert(queen:GetDistanceSqToInst(tower) <= 25, "boss left arena")
    p.Physics:Teleport(x+1, 0, z)
    queen.components.health:DoDelta(-450)
    local flight = queen.fkv_flight
    for _ = 1, 20 do
        coroutine.yield(.1)
        if flight.leg then break end
    end
    local leg = assert(flight.leg, "missing dive")
    assert(flight.phase == 2 and #flight.marks > 0)
    local mark = flight.marks[1]
    local health = p.components.health
    health:SetPercent(1)
    local before = health.currenthealth
    for _ = 1, 24 do
        coroutine.yield(.1)
        if flight.leg ~= leg then break end
    end
    assert(not mark:IsValid() and flight.leg and flight.leg.second, "missing second dive")
    assert(health.currenthealth < before, "dive missed stationary target")
    print("[Vigil] First dive hit", before, health.currenthealth)
    -- 站在第二段路径法线外三步，第一轮灼印尚未落下。
    leg = flight.leg
    local du, dv = leg.tx-leg.x, leg.tz-leg.z
    local distance = math.sqrt(du*du + dv*dv)
    p.Physics:Teleport((leg.x+leg.tx)/2-3*dv/distance, 0, (leg.z+leg.tz)/2+3*du/distance)
    before = health.currenthealth
    for _ = 1, 20 do
        coroutine.yield(.1)
        if flight.leg ~= leg then break end
    end
    assert(not flight.leg and health.currenthealth >= before, "dodge")
    queen.components.health:DoDelta(-400)
    for _ = 1, 38 do
        coroutine.yield(.1)
        if flight.leg and flight.leg.second then break end
    end
    assert(flight.phase == 3 and flight.leg and flight.leg.second, "no return")
    print("[Vigil] Dodged retargeted dive, return path signalled")
    mark = flight.marks[1]
    queen.components.health:DoDelta(-2000)
    coroutine.yield(.5)
    assert(not mark:IsValid() and not queen:IsValid())
    assert(run.wins == 2 and p.fkv.wins == 2 and q.fkv.wins == 1)
    assert(p.components.inventory:Has("fkv_heart", 3) and p.components.inventory:Has("fkv_silk", 6))
    print("[Vigil] Eclipse, arena anchor and double loot OK")
    p.Physics:Teleport(x+1, 0, z)
    coroutine.yield(.5)
    talk()
    choose(3)
    choose(1)
    local mob = p.fkv.run.runtime.mobs[1]
    p:Remove()
    assert(not mob:IsValid() and not tower.fkv_run)
end

return function(G)
    local world = G.TheWorld
    assert(world.ismastersim and not G.TheNet:IsOnlineMode() and #G.AllPlayers == 0 and not world.fkv_probe)
    world.fkv_probe = true
    local spawned = {}
    local co = coroutine.create(function() verify(G, spawned) end)
    local function step()
        local ok, delay = coroutine.resume(co)
        if ok and coroutine.status(co) ~= "dead" then
            world:DoTaskInTime(delay, step)
            return
        end
        if ok then print("[Vigil] PASS") else print("[Vigil] FAIL", delay) end
        for _, i in ipairs(spawned) do if i:IsValid() then i:Remove() end end
        world.fkv_probe = nil
    end
    step()
end
