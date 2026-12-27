-- 保持游戏自然计时，只调整相位分段。季节变化后记住新分段供结束时恢复。
local sky = {}

local function segments(world)
    local clock = world.net and world.net.components.clock
    return clock and clock:OnSave().segs
end

function sky.hold(world, state, phase)
    local current = segments(world)
    if current and current[phase] ~= 16 then
        state.normal = current
        world:PushEvent("ms_setclocksegs", { [phase] = 16 })
    end
end

function sky.release(world, state)
    if state.normal then world:PushEvent("ms_setclocksegs", state.normal) end
end

function sky.full(world, state)
    if not state.moon then
        state.moon = { moonphase = world.state.moonphase, iswaxing = world.state.iswaxingmoon }
    end
    -- 不占用其他活动的 ms_lockmoonphase 锁。自然跨天、读档或外部改月相后补回。
    if world.state.moonphase ~= "full" then
        world:PushEvent("ms_setmoonphase", { moonphase = "full", iswaxing = true })
    end
end

function sky.restore(world, state)
    if state.moon then world:PushEvent("ms_setmoonphase", state.moon) end
end

return sky
