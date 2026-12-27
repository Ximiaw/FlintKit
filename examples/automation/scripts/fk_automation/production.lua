-- 只从主模拟端的事件计时器进入。档位、进度和压力归实体所有，连接每次重新计算。
local M = {}
local crops = { grass = "cutgrass", sapling = "twigs", berrybush = "berries", berrybush2 = "berries" }
local excluded = { "INLIMBO", "burnt", "fire", "NOCLICK" }
local running = { ["运转中"] = true, ["出货"] = true, ["充压"] = true }
local capacity = 60

local function nearest(G, inst, radius, tags, accept)
    local x, y, z = inst.Transform:GetWorldPosition()
    local best, distance
    for _, other in ipairs(G.TheSim:FindEntities(x, y, z, radius, tags, excluded)) do
        if other:IsValid() and accept(other) then
            local d = inst:GetDistanceSqToInst(other)
            if not best or d < distance or (d == distance and other.GUID < best.GUID) then
                best, distance = other, d
            end
        end
    end
    return best
end

local function plant(G, inst, mode)
    return nearest(G, inst, 8, { "pickable" }, function(other)
        local p = other.components.pickable
        return p and crops[other.prefab] and p.product == crops[other.prefab]
            and (not mode.product or mode.product == p.product) and p:CanBePicked()
            and not p.droppicked and not p.use_lootdropper_for_product
    end)
end

local function display(inst, status)
    local data = inst.fk_store.data
    local active = running[status] == true
    if inst.fk_active ~= active then
        inst.fk_active = active
        inst.AnimState:PlayAnimation(active and "work" or "idle", true)
    end
    local net = inst.fk_panel
    local values = { status = status, mode = data.mode, progress = data.progress, pressure = data.pressure }
    for key, value in pairs(values) do
        if net:get(key) ~= value then net:set(key, value) end
    end
end

local function boiler_status(hub)
    local store = hub.fk_store
    if store.blocked then return "存档异常" end
    local data = store.data
    if data.mode == 0 then return "停机" end
    if data.pressure == capacity then return "满压" end
    if data.pressure > 0 then return "运转中" end
    local mode = hub.fk_spec.modes[data.mode]
    if mode.fuel and hub.components.container:Has(mode.fuel, 1) then return "待命" end
    return mode.fuel and "缺燃料" or "等风"
end

local function available(hub)
    return hub.fk_store and hub.components.container
end

-- 一次至多添一份燃料。多台设备共享余压，待机时不烧库存。
local function charge(hub, job)
    local data, box = hub.fk_store.data, hub.components.container
    if data.pressure >= job.cost then return true end
    local mode = hub.fk_spec.modes[data.mode]
    -- 燃料与原料可能同名，如焖炭时烧木头。必须先留足本单原料。
    local reserve = job.inputs and job.inputs[mode.fuel] or 0
    if mode.fuel and box:Has(mode.fuel, 1 + reserve) then
        box:ConsumeByName(mode.fuel, 1)
        data.pressure = data.pressure + mode.units
    end
    return data.pressure >= job.cost
end

local function harvest(inst, target, box)
    local ok, loot = target.components.pickable:Pick(inst)
    if not ok then return false end
    -- 原版无背包采摘者的收获物落在植株脚下，直接收回返回的实体。
    for _, item in ipairs(loot or {}) do
        if item:IsValid() then box:GiveItem(item, nil, nil, false) end
    end
    return true
end

local function manufacture(G, mode, box)
    local output = G.SpawnPrefab(mode.product)
    if not output then return false, "产物缺失" end
    if box:CanAcceptCount(output, 1) < 1 or not box:GiveItem(output, nil, nil, false) then
        if output:IsValid() then output:Remove() end
        return false, "仓满"
    end
    for id, count in pairs(mode.inputs or {}) do box:ConsumeByName(id, count) end
    return true
end

-- 在满仓时先看有无可合堆的位置，避免每轮生成又移除同一个产物。
-- 最终交付仍由 CanAcceptCount 核对皮肤等堆叠条件。
local function space(box, product)
    if not box:IsFull() then return true end
    for _, item in pairs(box.slots) do
        local stack = item.components.stackable
        if item.prefab == product and stack and not stack:IsFull() then return true end
    end
    return false
end

local function process(G, inst, hub, mode)
    local data, steam = inst.fk_store.data, hub.fk_store.data
    local box, target = hub.components.container
    if hub.fk_store.blocked or steam.mode == 0 then return "锅炉停机" end
    local key = inst.fk_spec.key
    if key == "wind" then
        if G.TheWorld:HasTag("cave") then return "洞穴无风" end
        if steam.pressure >= capacity then return "满压" end
    else
        for id, count in pairs(mode.inputs or {}) do
            if not box:Has(id, count) then return "缺原料" end
        end
        if key == "reaper" then
            if box:IsFull() then return "留一空格" end
            target = plant(G, inst, mode)
            if not target then return "等待成熟" end
        elseif not space(box, mode.product) then
            return "仓满"
        end
        if not charge(hub, mode) then return "等压力" end
    end
    data.progress = math.min(mode.seconds, data.progress + 2)
    if data.progress < mode.seconds then return "运转中" end
    if key == "wind" then
        local state = G.TheWorld.state
        local gain = (state.israining or state.issnowing) and 2 or 1
        steam.pressure = math.min(capacity, steam.pressure + gain)
    elseif target then
        if not harvest(inst, target, box) then return "等待成熟" end
    else
        local ok, why = manufacture(G, mode, box)
        if not ok then return why end
    end
    steam.pressure = steam.pressure - mode.cost
    data.progress = 0
    return key == "wind" and "充压" or "出货"
end

function M.tick(G, inst)
    local spec, store = inst.fk_spec, inst.fk_store
    if store.blocked then return display(inst, "存档异常") end
    if spec.key == "boiler" then return display(inst, boiler_status(inst)) end
    local mode = spec.modes[store.data.mode]
    if not mode then return display(inst, "停机") end
    local hub = nearest(G, inst, 12, { "fk_steam_hub" }, available)
    if not hub then return display(inst, "需附近锅炉") end
    if hub.fk_busy then return end
    hub.fk_busy = true
    local status = process(G, inst, hub, mode)
    hub.fk_busy = nil
    display(hub, boiler_status(hub))
    display(inst, status)
end

function M.reset(inst)
    display(inst, inst.fk_store.data.mode == 0 and "停机" or "待命")
end

function M.shift(G, inst)
    local store = inst.fk_store
    if not store or store.blocked or inst.fk_busy then return false end
    local now = G.GetTime()
    if inst.fk_next and now < inst.fk_next then return false end
    inst.fk_next = now + .5
    local data = store.data
    data.mode = (data.mode + 1) % (#inst.fk_spec.modes + 1)
    data.progress = 0
    M.reset(inst)
    return true
end

function M.title(inst)
    local panel, spec = inst.fk_panel, inst.fk_spec
    local mode = spec.modes[panel:get("mode")]
    local status = panel:get("status")
    local label = mode and mode.label or "关闭"
    if spec.key == "boiler" then
        label = label .. "  " .. panel:get("pressure") .. "/" .. capacity .. "压"
    elseif mode then
        label = label .. "  " .. panel:get("progress") .. "/" .. mode.seconds .. "秒"
        if mode.cost > 0 then label = label .. "  " .. mode.cost .. "压" end
    end
    return spec.name .. " · " .. status .. "\n" .. label
end

return M
