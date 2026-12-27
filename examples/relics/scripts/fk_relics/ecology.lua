local fields = require("fk_relics.ecology.fields")
local sky = require("fk_relics.ecology.sky")
local track_growth = require("fk_relics.ecology.growth")

local SPEED_KEY = "fk_sun_fatigue"
local MOON_KEY = "fk_full_moon"

local function clear_player(p)
    if p._fk_fatigued then
        if p.components.locomotor then p.components.locomotor:RemoveExternalSpeedMultiplier(p, SPEED_KEY) end
        p._fk_fatigued = nil
    end
    if p._fk_lunar then
        if p.components.sanity then p.components.sanity:EnableLunacy(false, MOON_KEY) end
        p._fk_lunar = nil
    end
end

local function leave(world)
    for player in pairs(world._fk_participants or {}) do
        if player:IsValid() then clear_player(player) end
    end
    world._fk_participants = nil
    fields.clear(world)
end

-- 引擎实体不能写入世界组件的存档，只有玩家的疲劳值和时钟数据进 state。
local function update(G, world, players)
    local current = {}
    for _, player in ipairs(players) do current[player] = true end
    for player in pairs(world._fk_participants or {}) do
        if not current[player] and player:IsValid() then clear_player(player) end
    end
    world._fk_participants = current
    fields.update(G, world)
    world._fk_tick = (world._fk_tick or 0) + 1
    return world._fk_tick
end

local function fatigue(state, p, threshold)
    local key = p.userid or tostring(p.GUID)
    local stats = state.fatigue[key] or { awake = 0, idle = 0 }
    state.fatigue[key] = stats
    local sg = p.sg
    local sleep = p:HasTag("sleeping") or (sg and (sg:HasStateTag("bedroll") or sg:HasStateTag("tent")))
    stats.idle = sg and sg:HasStateTag("idle") and stats.idle + 1 or 0
    if sleep or stats.idle >= 10 then
        stats.awake = math.max(0, stats.awake - (sleep and 30 or 12))
    else
        stats.awake = math.min(threshold, stats.awake + 1)
    end
    if stats.awake >= threshold then stats.fatigued = true end
    if stats.awake == 0 then stats.fatigued = nil end
    if stats.fatigued and not p._fk_fatigued and p.components.locomotor then
        p.components.locomotor:SetExternalSpeedMultiplier(p, SPEED_KEY, 0.75)
        p._fk_fatigued = true
        if p.components.talker then p.components.talker:Say("困得迈不开腿了……站定歇一会吧。") end
    elseif stats.awake == 0 and p._fk_fatigued then
        clear_player(p)
        if p.components.talker then p.components.talker:Say("休息好了！") end
    end
end

return function(app, G, chain)
    fields.register(app, G, chain)
    local growth = track_growth(app, G, chain)

    local function day_enter(world, state)
        world._fk_tick = 0
        state.fatigue = state.fatigue or {}
        sky.hold(world, state, "day")
    end
    local function day_tick(world, state, players)
        sky.hold(world, state, "day")
        local tick = update(G, world, players)
        for _, p in ipairs(players) do
            fatigue(state, p, G.TUNING.TOTAL_DAY_TIME / 2)
            fields.day(G, world, p, tick)
        end
    end
    local function day_leave(world, state)
        leave(world)
        sky.release(world, state)
    end

    local function night_enter(world, state)
        world._fk_tick = 0
        sky.hold(world, state, "night")
    end
    local function night_tick(world, state)
        sky.hold(world, state, "night")
        world._fk_tick = world._fk_tick + 1
        growth(world._fk_tick)
    end

    local function moon_enter(world, state)
        world._fk_tick = 0
        sky.full(world, state)
    end
    local function moon_tick(world, state, players)
        sky.full(world, state)
        local tick = update(G, world, players)
        for _, p in ipairs(players) do
            if not p._fk_lunar and p.components.sanity then
                p.components.sanity:EnableLunacy(true, MOON_KEY)
                p._fk_lunar = true
            end
            fields.moon(G, world, p, tick)
        end
    end
    local function moon_leave(world, state)
        leave(world)
        sky.restore(world, state)
    end

    local function life_enter(world) world._fk_tick = 0 end
    local function life_tick(world, _, players)
        local tick = update(G, world, players)
        for _, p in ipairs(players) do fields.life(G, world, p, tick) end
    end

    if chain then
        app:regimes():new():set_id("day"):set_enter(day_enter):set_tick(day_tick):set_leave(day_leave):finish()
        app:regimes():new()
            :set_id("night"):set_enter(night_enter):set_tick(night_tick):set_leave(sky.release)
            :finish()
        app:regimes():new():set_id("moon"):set_enter(moon_enter):set_tick(moon_tick):set_leave(moon_leave):finish()
        app:regimes():new():set_id("life"):set_enter(life_enter):set_tick(life_tick):set_leave(leave):finish()
    else
        app:add("regimes", { id = "day", enter = day_enter, tick = day_tick, leave = day_leave })
        app:add("regimes", { id = "night", enter = night_enter, tick = night_tick, leave = sky.release })
        app:add("regimes", { id = "moon", enter = moon_enter, tick = moon_tick, leave = moon_leave })
        app:add("regimes", { id = "life", enter = life_enter, tick = life_tick, leave = leave })
    end
end
