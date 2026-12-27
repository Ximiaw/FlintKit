-- 短时花粉、月岛生物和荆棘都归本轮献祭管理，不重写地图或原生植被。
local fields = {}
local CAP = 64
local EXCLUDE = { "INLIMBO", "burnt", "stump" }

local function captured(inst)
    -- 月蛾入包后归玩家所有，即使立刻存档也能保留。
    inst.persists = true
end

local function release(entry)
    local inst = entry.inst
    if inst:IsValid() and not inst.persists then inst:Remove() end
end

function fields.clear(world)
    for _, entry in ipairs(world._fk_fields or {}) do release(entry) end
    world._fk_fields = nil
end

local function spawn(G, world, name, x, z, lifetime, host)
    local list = world._fk_fields
    if #list >= CAP or not world.Map:IsPassableAtPoint(x, 0, z)
        or world.Map:IsOceanAtPoint(x, 0, z) then return end
    local inst = G.SpawnPrefab(name)
    if inst then
        inst.persists = false
        if name == "moonbutterfly" then inst:ListenForEvent("onputininventory", captured) end
        inst.Transform:SetPosition(x, 0, z)
        list[#list + 1] = { inst = inst, left = lifetime, host = host }
    end
    return inst
end

local function beside(G, world, origin, name, distance, lifetime, buffer)
    local x, _, z = origin.Transform:GetWorldPosition()
    local start = math.random() * 2 * math.pi
    for i = 1, 6 do
        local angle = start + i * math.pi / 3
        local a, b = x + math.cos(angle) * distance, z + math.sin(angle) * distance
        if not buffer or #G.TheSim:FindEntities(a, 0, b, buffer, nil, EXCLUDE,
            { "tree", "structure", "wall", "player", "blocker" }) == 0 then
            local inst = spawn(G, world, name, a, b, lifetime)
            if inst then return inst end
        end
    end
end

local function near(G, origin, radius, tag)
    local x, _, z = origin.Transform:GetWorldPosition()
    return G.TheSim:FindEntities(x, 0, z, radius, { tag }, EXCLUDE)
end

function fields.update(G, world)
    local list = world._fk_fields or {}
    world._fk_fields = list
    for i = #list, 1, -1 do
        local entry = list[i]
        entry.left = entry.left - 1
        if entry.left <= 0 or not entry.inst:IsValid() or entry.inst.persists
            or (entry.host and not entry.host:IsValid()) then
            release(entry)
            table.remove(list, i)
        elseif entry.inst.prefab == "fk_sun_pollen" and entry.left == 8 then
            -- 第二代只存活 8 秒，不再繁殖。
            beside(G, world, entry.inst, "fk_sun_pollen", 3, 8)
        end
    end
end

function fields.day(G, world, player, tick)
    if tick % 12 == 1 then
        local flower = near(G, player, 8, "flower")[1]
        beside(G, world, flower or player, "fk_sun_pollen", flower and 1 or 2, 13)
    end
    if tick % 4 == 0 and player.components.sanity and near(G, player, 2.5, "fk_pollen")[1] then
        player.components.sanity:DoDelta(-2)
    end
end

function fields.moon(G, world, player, tick)
    if tick % 20 == 1 and #near(G, player, 16, "moon_tree") < 4 then
        local tree = beside(G, world, player, "moon_tree_short", 8 + math.random(4), 120, 3)
        if tree then beside(G, world, tree, "moonbutterfly", 2, 60) end
    end
end

function fields.life(G, world, player, tick)
    if tick % 6 ~= 1 then return end
    local count = 0
    for _, plant in ipairs(near(G, player, 18, "plant")) do
        if #world._fk_fields > CAP - 2 then break end
        if not near(G, plant, 4, "fk_thorn_flower")[1] then
            local x, _, z = plant.Transform:GetWorldPosition()
            if spawn(G, world, "fk_tangle", x, z, 60, plant) then
                spawn(G, world, "fk_thorn_flower", x, z, 60, plant)
                count = count + 1
                if count >= 3 then break end
            end
        end
    end
end

function fields.listen(G, player)
    local function sting(inst, target, radius)
        if G.TheWorld.fk_regime ~= "life" or inst:HasTag("playerghost") then return end
        if not target or not target:IsValid() then return end
        local hp = inst.components.health
        if hp and not hp:IsDead() and near(G, target, radius, "fk_thorn_flower")[1] then
            hp:DoDelta(-8, false, "fk_thorn_flower")
            inst:PushEvent("thorns")
        end
    end
    player:ListenForEvent("onattackother", function(inst) sting(inst, inst, 5) end)
    player:ListenForEvent("working", function(inst, data) sting(inst, data and data.target, 0.75) end)
    player:ListenForEvent("picksomething", function(inst, data) sting(inst, data and data.object, 0.75) end)
end

function fields.register(app, G, chain)
    local function decoration(id, build, anim, size, colour, tag)
        local assets = { G.Asset("ANIM", "anim/" .. build .. ".zip") }
        local tags = { "NOCLICK", tag }
        local function common_init(inst)
            inst.Transform:SetScale(size, size, size)
            inst.AnimState:SetMultColour(colour[1], colour[2], colour[3], colour[4])
        end
        local function server_init(inst) inst.persists = false end
        if chain then
            app:prefabs():new()
                :set_prefab_name(id):set_assets(assets):set_bank(build):set_build(build)
                :set_animation(anim, true):set_tags(tags):set_common_postinit(common_init)
                :set_master_postinit(server_init):finish()
        else
            app:add("prefabs", {
                prefab_name = id, assets = assets, banks = build, build = build, animation = anim, loop = true,
                tags = tags, common_postinit = common_init, master_postinit = server_init,
            })
        end
    end
    decoration("fk_tangle", "trap_bramble", "idle", 1.25, { 0.5, 1, 0.6, 1 }, "fk_tangle")
    decoration("fk_thorn_flower", "flowers", "rose", 2, { 1, 0.55, 0.8, 1 }, "fk_thorn_flower")
    decoration("fk_sun_pollen", "sporecloud", "sporecloud_loop", 0.9, { 1, 0.85, 0.2, 0.6 }, "fk_pollen")
    local function player_callback(inst) fields.listen(G, inst) end
    if chain then
        app:hooks():new():set_kind("player"):set_side("master"):set_fn(player_callback):finish()
    else
        app:add("hooks", { kind = "player", side = "master", fn = player_callback })
    end
end

return fields
