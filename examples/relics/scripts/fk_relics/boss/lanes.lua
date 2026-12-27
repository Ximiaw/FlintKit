-- The chain runs clockwise. Each gem fires perpendicular to its side.
local Lanes = {}
local HALF = 6
local directions = {
    { dx = 0, dz = 1, heading = 0 },
    { dx = -1, dz = 0, heading = -90 },
    { dx = 0, dz = -1, heading = 180 },
    { dx = 1, dz = 0, heading = 90 },
}

function Lanes.positions(chain, cx, cz)
    local layout, counts = chain:layout(), { 0, 0, 0, 0 }
    for _, pos in ipairs(layout) do counts[pos.side] = counts[pos.side] + 1 end
    for _, pos in ipairs(layout) do
        local side = directions[pos.side]
        local along = ((pos.slot - .5) * 2 / counts[pos.side] - 1) * HALF
        pos.x = cx + side.dz * along - side.dx * HALF
        pos.z = cz - side.dx * along - side.dz * HALF
        pos.dx, pos.dz, pos.heading = side.dx, side.dz, side.heading
    end
    return layout
end

function Lanes.near(player, x, z, radius)
    if not player:IsValid() or player:HasTag("playerghost") or player:HasTag("INLIMBO")
        or not player.components.health or player.components.health:IsDead() then
        return false
    end
    local px, _, pz = player.Transform:GetWorldPosition()
    return (px - x)^2 + (pz - z)^2 <= radius^2
end

-- Track signed distances so a fast player crossing the shadow strip between ticks is still hit.
function Lanes.touches(line, player)
    local x, _, z = player.Transform:GetWorldPosition()
    local along = (x - line.x) * line.dx + (z - line.z) * line.dz
    local across = (x - line.x) * line.dz - (z - line.z) * line.dx
    local previous = line.previous[player]
    if along < -.65 or along > 2 * HALF + .65 then
        line.previous[player] = nil
        return false
    end
    line.previous[player] = across
    return math.abs(across) <= .85 or line.gem == "purple" and previous ~= nil and previous * across < 0
end

local function slow(player)
    local key = "fk_archive_quake"
    if player.fk_quake_task then player.fk_quake_task:Cancel() end
    player.components.locomotor:SetExternalSpeedMultiplier(player, key, .55)
    player.fk_quake_task = player:DoTaskInTime(3, function(inst)
        inst.fk_quake_task = nil
        if inst.components.locomotor then
            inst.components.locomotor:RemoveExternalSpeedMultiplier(inst, key)
        end
    end)
end

function Lanes.apply(gem, player, source)
    local c = player.components
    if gem == "red" then
        c.health:DoFireDamage(25, source, true)
    elseif gem == "blue" and c.freezable then
        c.freezable:AddColdness(4, 2)
    elseif gem == "orange" and c.locomotor then
        slow(player)
    elseif gem == "yellow" then
        -- Direct damage ignores armor and absorption, but keeps invincibility.
        c.health:DoDelta(-25, false, "fk_archive_laser", false, source, true)
    elseif gem == "purple" and c.sanity then
        c.sanity:DoDelta(-18)
    elseif gem == "green" then
        c.health:DoDelta(-10, true, "fk_archive_spores", false, source)
    end
end

local function pulse(arena, lines, tick)
    for _, player in ipairs(arena.G.AllPlayers) do
        if Lanes.near(player, arena.x, arena.z, 12) then
            for _, line in ipairs(lines) do
                if tick <= line.duration and tick >= (line.next_hit[player] or 0)
                    and Lanes.touches(line, player) then
                    line.next_hit[player] = line.gem == "green" and tick + 8 or math.huge
                    Lanes.apply(line.gem, player, arena.anchor)
                    if player.components.health:IsDead() then break end
                end
            end
        end
    end
end

local function clear(fx)
    for _, marker in ipairs(fx) do
        if marker:IsValid() then marker:Remove() end
    end
end

function Lanes.cancel(arena)
    if arena.cast then
        arena.cast.task:Cancel()
        clear(arena.cast.markers)
        arena.cast = nil
    end
end

-- Telegraph for one second, then activate the announced lanes even if the chain shifted.
function Lanes.cast(arena, selected, view)
    Lanes.cancel(arena)
    local cast = { markers = {} }
    local layout = Lanes.positions(arena.chain, arena.x, arena.z)
    local lines = {}
    for _, index in ipairs(selected) do
        local line = layout[index]
        line.gem = arena.chain.parts[index].gem
        line.duration = line.gem == "green" and 23 or line.gem == "purple" and 15 or 0
        line.previous, line.next_hit = {}, {}
        lines[#lines + 1] = line
        view.mark(arena.G, line, cast.markers)
    end

    local tick = -8
    arena.cast = cast
    cast.task = arena.anchor:DoPeriodicTask(.125, function()
        tick = tick + 1
        if tick == 0 then
            clear(cast.markers)
            cast.markers = {}
            for _, line in ipairs(lines) do view.strike(arena.G, line, cast.markers) end
        end
        if tick >= 0 then pulse(arena, lines, tick) end
        if tick == 24 then Lanes.cancel(arena) end
    end, .125)
end

return Lanes
