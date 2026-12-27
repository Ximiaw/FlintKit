-- 弱键只跟踪有生长或再生组件的实体，每秒处理一个分组，避免遍历整个世界。
local INTERVAL = 8

local function slow(G, plant)
    local c = plant.components
    if c.growable and c.growable:IsGrowing() and not c.growable:IsPaused() then
        c.growable:ExtendGrowTime(INTERVAL / 2)
    end

    local pick = c.pickable
    if not pick or pick.paused or pick.canbepicked or pick.cycles_left == 0 or plant:HasTag("withered") then
        return
    end
    if pick.useexternaltimer then
        if pick.getregentimertime and pick.setregentimertime
            and pick.regentimerexists and pick.regentimerexists(plant) then
            local time = pick.getregentimertime(plant)
            if time then pick.setregentimertime(plant, time + INTERVAL / 2) end
        end
    elseif pick.task and pick.targettime then
        -- Resume 会再次应用春季加速，先抵消该系数以免不断缩短剩余时间。
        pick:Pause()
        pick.pause_time = (pick.pause_time + INTERVAL / 2) / G.SpringGrowthMod(1)
        pick:Resume()
    end
end

return function(app, G, chain)
    local buckets = {}
    for i = 1, INTERVAL do buckets[i] = setmetatable({}, { __mode = "k" }) end
    local function track(_, inst)
        if G.TheWorld and G.TheWorld.ismastersim and not G.TheWorld:HasTag("cave") then
            buckets[inst.GUID % INTERVAL + 1][inst] = true
        end
    end
    for _, name in ipairs({ "growable", "pickable" }) do
        if chain then
            app:hooks():new():set_kind("component"):set_target(name):set_fn(track):finish()
        else
            app:add("hooks", { kind = "component", target = name, fn = track })
        end
    end

    return function(tick)
        local list = buckets[(tick - 1) % INTERVAL + 1]
        for inst in pairs(list) do
            if not inst:IsValid() then
                list[inst] = nil
            elseif inst:HasTag("plant") or inst:HasTag("tree") then
                slow(G, inst)
            end
        end
    end
end
