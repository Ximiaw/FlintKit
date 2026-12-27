-- 仅供无人使用的离线测试世界。此文件不进入成品 Mod。
-- 通过专服控制台调用，见 docs/expedition.md。
local function check_world(G)
    local w = G.TheWorld
    assert(w.ismastersim and w:HasTag("forest") and not G.TheNet:IsOnlineMode(), "offline forest only")
    assert(#G.AllPlayers == 0 and not w.fk_running_probe, "test world must be empty")
    local tile = assert(G.WORLD_TILES.FK_STARDUST)
    local count = 0
    for _, id in ipairs(w.topology.ids) do
        if id:find(":fk_star_hollow", 1, true) then count = count + 1 end
    end
    assert(count >= 2, "missing custom rooms")
    print("[Expedition] WorldGen", tile, count)
    return w
end

local function journey(G, actors)
    local rpc = assert(G.GetModRPCHandler("fk_expedition", "act"))
    local function spawn(x, z)
        local p = G.SpawnPrefab("wilson")
        actors[#actors + 1] = p
        p.persists = false
        p.Physics:Teleport(x, 0, z)
        return p
    end
    local p = spawn(0, 0)
    local x, _, z = G.c_find("multiplayer_portal", 9001, p).Transform:GetWorldPosition()
    p.Physics:Teleport(x, 0, z)
    local function act(action, success)
        coroutine.yield(.35)
        local result
        if action == "buy" or action == "sell" then
            result = rpc(p, action, p.fk_explorer:get("request"))
        else
            result = rpc(p, action)
        end
        assert(result == (success ~= false), action .. ": " .. p.fk_explorer:get("hint"))
    end

    assert(not rpc(p, "buy", 999) and not rpc(p, "reward"))
    act("accept")
    assert(not rpc(p, "buy", 1) and p.fk_shop:balance() == 60)
    act("buy")
    coroutine.yield(.35)
    assert(not rpc(p, "buy", 1) and p.fk_shop:balance() == 55)
    act("buy")
    act("equip")
    act("upgrade")
    act("socket")
    act("train")
    act("train")
    act("promote")
    assert(p.fk_power == 15 and p.fk_shop:balance() == 50 and p.fk_shop:count("stardust") == 0)
    print("[Expedition] Economy Equipment Profession", p.fk_explorer:get("growth"))
    act("travel")
    act("enter")
    act("strike")
    act("strike", false)
    act("travel", false)
    assert(p.fk_ruins.data.hp == 33)
    local saved = p.fk_record:save()
    local guard = p.fk_ruins.runtime.guard
    p:Remove()
    assert(not guard:IsValid())
    local d = saved.data.ruins
    p = spawn(d.x, d.z)
    assert(p.fk_record:load(saved) and p.fk_ruins.state == "paused")
    act("enter")
    assert(p.fk_ruins.data.hp == 33 and p.fk_ruins:remaining() <= d.left)
    coroutine.yield(3.7)
    assert(p.fk_ruins.runtime.guard.fk_agent.state == "ward")
    print("[Expedition] AI Dungeon resume", p.fk_explorer:get("ruins"))
    for _ = 1, 10 do
        if p.fk_ruins.state ~= "active" then break end
        coroutine.yield(.45)
        act("strike")
    end
    assert(p.fk_ruins.wins == 1 and p.fk_quest:state() == "ready")
    act("claim")
    act("claim", false)
    assert(p.fk_shop:balance() == 70 and p.fk_power == 18)
    act("travel")
    assert(not p.fk_origin)
    print("[Expedition] Quest", p.fk_explorer:get("town"), p.fk_explorer:get("growth"))
end

return function(G)
    local world = check_world(G)
    local actors = {}
    world.fk_running_probe = true
    local co = coroutine.create(function() journey(G, actors) end)
    local function step()
        local ok, delay = coroutine.resume(co)
        if ok and coroutine.status(co) ~= "dead" then
            world:DoTaskInTime(delay, step)
            return
        end
        for _, p in ipairs(actors) do if p:IsValid() then p:Remove() end end
        world.fk_running_probe = nil
        if ok then print("[Expedition] PASS") else print("[Expedition] FAIL", delay) end
    end
    step()
end
