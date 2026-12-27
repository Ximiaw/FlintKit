-- 使用新地图的实际节点，不假定世界种子或固定坐标。
local function clear(G, x, z)
    local map = G.TheWorld.Map
    return map:IsAboveGroundAtPoint(x, 0, z) and map:IsPassableAtPoint(x, 0, z)
        and not map:GetPlatformAtPoint(x, 0, z)
        and #G.TheSim:FindEntities(x, 0, z, 1, nil, { "INLIMBO" }, { "structure", "tree", "boulder" }) == 0
end

local function nearby(G, x, z, tile)
    for radius = 0, 12, 2 do
        for i = 1, 8 do
            local a = i * math.pi / 4
            local tx, tz = x + radius * math.cos(a), z + radius * math.sin(a)
            if (not tile or G.TheWorld.Map:GetTileAtPoint(tx, 0, tz) == tile) and clear(G, tx, tz) then
                return tx, tz
            end
        end
    end
end

local function grove(G)
    local topology = G.TheWorld.topology
    for i, name in ipairs(topology.ids) do
        if name:find(":fk_star_hollow", 1, true) then
            local node = topology.nodes[i]
            local x, z = nearby(G, node.x, node.y, G.WORLD_TILES.FK_STARDUST)
            if x then return x, z end
        end
    end
end

return function(G)
    return function(p)
        if p.fk_ruins.state == "active" then return false, "请先结束挑战" end
        local map = G.TheWorld.Map
        local x, _, z = p.Transform:GetWorldPosition()
        if not G.TheWorld:HasTag("forest") or not map:IsAboveGroundAtPoint(x, 0, z)
            or map:GetPlatformAtPoint(x, 0, z) or p:HasTag("riding") or (p.sg and p.sg:HasStateTag("busy")) then
            return false, "请在地表陆地上站稳"
        end
        local origin = p.fk_origin
        local tx, tz
        if origin then
            tx, tz = nearby(G, origin.x, origin.z)
            if not tx then return false, "原地附近无法落脚" end
            p.fk_origin = nil
        else
            tx, tz = grove(G)
            if not tx then return false, "找不到星林，请用新默认地表世界" end
            p.fk_origin = { x = x, z = z }
        end
        p.Physics:Teleport(tx, 0, tz)
        return true, origin and "已返回出发地" or "抵达星林，再点一次返回"
    end
end
