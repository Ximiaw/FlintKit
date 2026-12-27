local register_ice = require("fk_relics.weather.ice")
local register_torch = require("fk_relics.weather.torch")

local function spawn(G, prefab, x, z, height)
    local inst = G.SpawnPrefab(prefab)
    inst.Transform:SetPosition(x, height or 0, z)
    return inst
end

local function set_temperature(net, mode)
    -- The surface temperature component runs on both sides. Only the mode is replicated.
    local degrees = ({ 95, -35, 22 })[mode]
    net.components.worldtemperature:SetTemperatureMod(degrees and 0 or 1, degrees or 0)
end

local function network(app, G, chain)
    local function hook_callback(inst)
        inst.fk_climate = G.net_tinybyte(inst.GUID, "fk_relics.climate", "fk_climate_dirty")
        if not G.TheWorld.ismastersim then
            inst:ListenForEvent("fk_climate_dirty", function()
                set_temperature(inst, inst.fk_climate:value())
            end)
        end
    end
    if chain then
        app:hooks():new():set_kind("prefab"):set_target("forest_network"):set_fn(hook_callback):finish()
    else
        app:add("hooks", { kind = "prefab", target = "forest_network", fn = hook_callback })
    end
end

local function climate(world, mode, precipitation)
    world.net.fk_climate:set(mode)
    set_temperature(world.net, mode)
    world:PushEvent("ms_setprecipitationmode", precipitation)
end

local function wildfire(G, x, z)
    local excluded = { "INLIMBO", "wildfireprotected", "fire", "burnt", "fireimmune", "player", "structure" }
    local plants = G.TheSim:FindEntities(x, 0, z, 14, nil, excluded, { "tree", "plant" })
    for _, plant in ipairs(plants) do
        local fuel = plant.components.burnable
        if fuel and fuel.canlight ~= false and not fuel:IsBurning() and not fuel:IsSmoldering() then
            fuel:StartWildfire()
            return
        end
    end
end

-- A quake lifts loose items in place. A gust also pushes them downwind.
local function toss(G, x, z, vx, vz)
    local excluded = { "INLIMBO", "heavy", "irreplaceable", "flying", "projectile", "FX" }
    local items = G.TheSim:FindEntities(x, 0, z, 8, { "_inventoryitem" }, excluded)
    local remaining = 8
    for _, item in ipairs(items) do
        local inv = item.components.inventoryitem
        if inv and not (inv.owner or inv.nobounce or item.components.container)
            and item.Physics and item.Physics:IsActive() and item.Physics:GetMass() > 0 then
            item.Physics:SetVel(vx, 3.5, vz)
            inv:SetLanded(false, true)
            remaining = remaining - 1
            if remaining == 0 then break end
        end
    end
end

local function volcano(world, state, players, G)
    if #players == 0 or state.elapsed % 30 ~= 0 then return end
    local player = players[math.random(#players)]
    local x, _, z = player.Transform:GetWorldPosition()
    G.ShakeAllCameras(G.CAMERASHAKE.FULL, 1.2, .03, .35, player, 35)
    toss(G, x, z, 0, 0)
    for i = -1, 1 do
        local px, pz = x + 5 * i, z + 3 * i
        local rock = spawn(G, "shadowmeteor", px, pz)
        rock.AnimState:SetMultColour(1, .36, .12, 1)
        rock:SetSize("small", 0)
        world:DoTaskInTime(1.33, function()
            if world.fk_regime_state == state then spawn(G, "firesplash_fx", px, pz) end
        end)
    end
    if state.elapsed % 60 == 0 then wildfire(G, x, z) end
end

local function speed(player, multiplier)
    local motor = player.components.locomotor
    if motor then
        if multiplier == 1 then
            motor:RemoveExternalSpeedMultiplier(player, "fk_weather")
        else
            motor:SetExternalSpeedMultiplier(player, "fk_weather", multiplier)
        end
    end
end

local function hail_prefab(app, G, chain)
    local prefabs = { "ice", "mining_ice_fx" }
    local tags = { "FX", "NOCLICK" }
    local function server_init(inst)
        inst.persists = false
        local step, state = 0, G.TheWorld.fk_regime_state
        inst:DoPeriodicTask(.1, function()
            if G.TheWorld.fk_regime_state ~= state then
                inst:Remove()
                return
            end
            local x, _, z = inst.Transform:GetWorldPosition()
            step = step + 1
            if step < 10 then
                inst.Transform:SetPosition(x, 8 - .08 * step * step, z)
                return
            end
            spawn(G, "mining_ice_fx", x, z)
            for _, p in ipairs(G.TheSim:FindEntities(x, 0, z, 1.6, { "player" }, { "playerghost", "INLIMBO" })) do
                if p.components.health then p.components.health:DoDelta(-8, false, "fk_hail") end
            end
            inst:Remove()
        end)
    end
    if chain then
        app:prefabs():new()
            :set_prefab_name("fk_hail"):set_name("冰雹"):set_prefabs(prefabs):set_bank("ice")
            :set_build("ice"):set_animation("f1"):set_tags(tags):set_master_postinit(server_init):finish()
    else
        app:add("prefabs", {
            prefab_name = "fk_hail", name = "冰雹", prefabs = prefabs, banks = "ice", build = "ice",
            animation = "f1", tags = tags, master_postinit = server_init,
        })
    end
end

local function frost(ice, world, state, players, G)
    ice.tick(world, state, players)
    for _, p in ipairs(players) do
        local storm = state.elapsed % 40 < 16
        speed(p, storm and .68 or 1)
        if storm and state.elapsed % 6 == 0 then
            local x, _, z = p.Transform:GetWorldPosition()
            spawn(G, "splash_snow_fx", x, z)
            spawn(G, "fk_hail", x, z, 8)
            spawn(G, "fk_hail", x + 3, z - 2, 8)
            spawn(G, "fk_hail", x - 3, z + 2, 8)
        end
    end
end

local function puddle_prefab(app, G, chain)
    local prefabs = { "ice_puddle" }
    local tags = { "NOCLICK", "FX" }
    local function common_init(inst)
        inst.AnimState:SetLayer(G.LAYER_BACKGROUND)
        inst.AnimState:SetSortOrder(3)
        inst.AnimState:SetMultColour(.42, .72, 1, .84)
        inst.Transform:SetScale(1.6, 1.6, 1.6)
    end
    local function server_init(inst) inst.persists = false end
    if chain then
        app:prefabs():new()
            :set_prefab_name("fk_puddle"):set_name("积水"):set_prefabs(prefabs)
            :set_bank("ice_puddle"):set_build("ice_puddle"):set_animation("full"):set_tags(tags)
            :set_common_postinit(common_init):set_master_postinit(server_init):finish()
    else
        app:add("prefabs", {
            prefab_name = "fk_puddle", name = "积水", prefabs = prefabs, banks = "ice_puddle",
            build = "ice_puddle", animation = "full", tags = tags, common_postinit = common_init,
            master_postinit = server_init,
        })
    end
end

local function add_puddle(world, state, x, z, G)
    if not world.Map:IsPassableAtPoint(x, 0, z) or world.Map:GetPlatformAtPoint(x, 0, z) then return end
    for puddle in pairs(world.fk_puddles) do
        if puddle:GetDistanceSqToPoint(x, 0, z) <= 9 then return end
    end
    world.fk_puddles[spawn(G, "fk_puddle", x, z)] = state.elapsed + 36
end

local function awaken(world, player, G)
    if world.fk_trunk and world.fk_trunk:IsValid() then return end
    local x, _, z = player.Transform:GetWorldPosition()
    for i = 1, 8 do
        local angle = i * math.pi / 4
        local px, pz = x + 10 * math.cos(angle), z + 10 * math.sin(angle)
        if world.Map:IsPassableAtPoint(px, 0, pz) and not world.Map:GetPlatformAtPoint(px, 0, pz) then
            local tree = spawn(G, "leif", px, pz)
            tree.persists = false
            tree.components.combat:SetTarget(player)
            world.fk_trunk = tree
            break
        end
    end
end

local function storm(world, state, players, G)
    for puddle, expiry in pairs(world.fk_puddles) do
        if not puddle:IsValid() or state.elapsed >= expiry then
            if puddle:IsValid() then puddle:Remove() end
            world.fk_puddles[puddle] = nil
        end
    end
    local direction = math.rad(world.components.worldwind:GetWindAngle())
    for _, player in ipairs(players) do
        local x, _, z = player.Transform:GetWorldPosition()
        if state.elapsed % 8 == 0 then add_puddle(world, state, x, z, G) end
        if state.elapsed % 5 == 0 then
            toss(G, x, z, 4 * math.cos(direction), -4 * math.sin(direction))
        end
        local wind = .9 + .38 * math.cos(math.rad(player.Transform:GetRotation()) - direction)
        for puddle in pairs(world.fk_puddles) do
            if puddle:GetDistanceSqToPoint(x, 0, z) <= 4 then
                local moisture = player.components.moisture
                if moisture then moisture:DoDelta(3, true) end
                wind = wind * .65
                break
            end
        end
        speed(player, wind)
    end
    if #players > 0 and state.elapsed % 15 == 0 then
        local player = players[math.random(#players)]
        local x, _, z = player.Transform:GetWorldPosition()
        world:PushEvent("ms_sendlightningstrike", G.Vector3(x + math.random(-6, 6), 0, z + math.random(-6, 6)))
        if state.elapsed % 90 == 0 then awaken(world, player, G) end
    end
end

local function clear_storm(world)
    for puddle in pairs(world.fk_puddles) do
        if puddle:IsValid() then puddle:Remove() end
    end
    world.fk_puddles = nil
    if world.fk_trunk and world.fk_trunk:IsValid() then world.fk_trunk:Remove() end
    world.fk_trunk = nil
end

return function(app, G, chain)
    network(app, G, chain)
    register_torch(app, G, chain)
    hail_prefab(app, G, chain)
    puddle_prefab(app, G, chain)
    local ice = register_ice(app, G, chain)
    local function register(id, mode, tick)
        local function rule_enter(world, state)
            state.elapsed = state.elapsed or 0
            state.previous = state.previous or world.net.components.weather:OnSave().precipmode
            climate(world, mode, id == "volcano" and "never" or "always")
            if id == "frost" then ice.enter(world, state) end
            if id == "storm" then world.fk_puddles = {} end
        end
        local function rule_tick(world, state, players)
            state.elapsed = state.elapsed + 1
            if id ~= "volcano" then
                for _, p in ipairs(G.AllPlayers) do
                    if p:HasTag("playerghost") then speed(p, 1) end
                end
            end
            tick(world, state, players, G)
        end
        local function rule_leave(world, state)
            if id == "frost" then ice.leave(world, state) end
            if id == "storm" then clear_storm(world) end
            for _, p in ipairs(G.AllPlayers) do speed(p, 1) end
            climate(world, 0, state.previous or "dynamic")
        end
        if chain then
            app:regimes():new():set_id(id):set_enter(rule_enter):set_tick(rule_tick):set_leave(rule_leave):finish()
        else
            app:add("regimes", { id = id, enter = rule_enter, tick = rule_tick, leave = rule_leave })
        end
    end
    register("volcano", 1, volcano)
    register("frost", 2, function(...) frost(ice, ...) end)
    register("storm", 3, storm)
end
