-- Only the tile ledger persists. DST owns the underlying ground and the cracking sequence.
local LIMIT, RADIUS, REFREEZE = 96, 4, 45

local function remove_marker(world, key)
    local marker = world.fk_veins[key]
    if marker and marker:IsValid() then marker:Remove() end
    world.fk_veins[key] = nil
end

local function thaw(world, key, tile, G)
    remove_marker(world, key)
    if not tile.cooldown and world.Map:GetTile(tile.tx, tile.ty) == G.WORLD_TILES.OCEAN_ICE then
        local x, _, z = world.Map:GetTileCenterPoint(tile.tx, tile.ty)
        world.components.oceanicemanager:QueueDestroyForIceAtPoint(x, 0, z, { silent = true })
    end
end

local function marker_at(world, key, tile, G)
    local marker = world.fk_veins[key]
    if marker and marker:IsValid() then return end
    marker = G.SpawnPrefab("fk_frost_vein")
    marker.Transform:SetPosition(world.Map:GetTileCenterPoint(tile.tx, tile.ty))
    marker.fk_ice_key = key
    world.fk_veins[key] = marker
end

local function can_freeze(world, tx, ty, G)
    local ground = world.Map:GetTile(tx, ty)
    if not ground or (ground ~= G.WORLD_TILES.OCEAN_COASTAL and ground ~= G.WORLD_TILES.OCEAN_COASTAL_SHORE) then
        return false
    end
    local x, _, z = world.Map:GetTileCenterPoint(tx, ty)
    return not world.Map:GetPlatformAtPoint(x, 0, z)
        and #G.TheSim:FindEntities(x, 0, z, 8, { "walkableplatform" }) == 0
end

local function freeze(world, state, key, tx, ty, G)
    if can_freeze(world, tx, ty, G) and world.components.oceanicemanager:CreateIceAtTile(tx, ty) then
        local tile = { tx = tx, ty = ty, seen = state.elapsed }
        state.ice[key] = tile
        marker_at(world, key, tile, G)
        return true
    end
    return false
end

local function grow(world, state, player, budget, G)
    local cx, cy = world.Map:GetTileCoordsAtPoint(player.Transform:GetWorldPosition())
    for r = 0, RADIUS do
        for tx = cx - r, cx + r do
            for ty = cy - r, cy + r do
                if math.max(math.abs(tx - cx), math.abs(ty - cy)) == r then
                    local key = tx .. ":" .. ty
                    if not state.ice[key] and freeze(world, state, key, tx, ty, G) then
                        budget = budget - 1
                        if budget < 1 then return end
                    end
                end
            end
        end
    end
end

local function maintain(world, state, players, G)
    if not (world.components.oceanicemanager and world.components.undertile) then return end
    local count = 0
    for key, tile in pairs(state.ice) do
        local x, _, z = world.Map:GetTileCenterPoint(tile.tx, tile.ty)
        for _, player in ipairs(players) do
            if player:GetDistanceSqToPoint(x, 0, z) < 40 * 40 then
                tile.seen = state.elapsed
                break
            end
        end
        if state.elapsed - tile.seen >= 90 then
            thaw(world, key, tile, G)
            state.ice[key] = nil
        elseif tile.cooldown then
            if state.elapsed >= tile.cooldown then
                -- A boat or someone else's new tile may now occupy this position.
                state.ice[key] = nil
                freeze(world, state, key, tile.tx, tile.ty, G)
            end
        elseif world.Map:GetTile(tile.tx, tile.ty) ~= G.WORLD_TILES.OCEAN_ICE then
            remove_marker(world, key)
            tile.cooldown = state.elapsed + REFREEZE
        else
            marker_at(world, key, tile, G)
        end
        if state.ice[key] then count = count + 1 end
    end
    if count < LIMIT and #players > 0 and state.elapsed % 4 == 0 then
        local turn = (state.elapsed / 4 - 1) % #players + 1
        grow(world, state, players[turn], math.min(4, LIMIT - count), G)
    end
end

return function(app, G, chain)
    local prefabs = { "rock_ice" }
    local components = { "inspectable", "workable" }
    local function common_init(inst) inst.Transform:SetScale(.55, .55, .55) end
    local function server_init(inst)
        inst.persists = false
        local work = inst.components.workable
        work:SetWorkAction(G.ACTIONS.MINE)
        work:SetWorkLeft(2)
        work:SetOnFinishCallback(function(marker)
            local world, key = G.TheWorld, marker.fk_ice_key
            local state = world.fk_regime_state
            if world.fk_veins and world.fk_veins[key] == marker and state and state.ice[key] then
                thaw(world, key, state.ice[key], G)
                state.ice[key].cooldown = state.elapsed + REFREEZE
            else
                marker:Remove()
            end
        end)
    end
    if chain then
        app:prefabs():new()
            :set_prefab_name("fk_frost_vein"):set_name("冰脉")
            :set_describe("敲碎后请立刻离开冰面！"):set_bank("ice_boulder"):set_build("ice_boulder")
            :set_animation("low"):set_prefabs(prefabs):set_components(components):set_common_postinit(common_init)
            :set_master_postinit(server_init):finish()
    else
        app:add("prefabs", {
            prefab_name = "fk_frost_vein", name = "冰脉", describe = "敲碎后请立刻离开冰面！",
            bank = "ice_boulder", build = "ice_boulder", animation = "low", prefabs = prefabs,
            components = components, common_postinit = common_init, master_postinit = server_init,
        })
    end
    return {
        enter = function(world, state)
            world.fk_veins = {}
            state.ice = state.ice or {}
        end,
        tick = function(world, state, players) maintain(world, state, players, G) end,
        leave = function(world, state)
            for key, tile in pairs(state.ice) do thaw(world, key, tile, G) end
            world.fk_veins = nil
        end,
    }
end
