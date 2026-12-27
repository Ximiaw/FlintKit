-- 客户端收集候选，主模拟端再次核验执行时的角色、目标、物品和距离。
local check = require("mdst.check")
local methods = require("mdst.methods")
local graph = require("mdst.stategraph")

local kinds = { SCENE = true, INVENTORY = true, USEITEM = true, EQUIPPED = true, POINT = true }

local function valid(inst)
    return inst and inst:IsValid() and not inst:HasTag("INLIMBO")
end

local function player(inst)
    return valid(inst) and inst:HasTag("player") and not inst:HasTag("playerghost")
end

local function near(doer, target, point, range)
    local x, _, z = doer.Transform:GetWorldPosition()
    local tx, tz
    if point then
        tx, tz = point.x, point.z
    elseif target and target.Transform then
        tx, _, tz = target.Transform:GetWorldPosition()
    end
    if type(tx) ~= "number" or type(tz) ~= "number" then return false end
    return (tx - x)^2 + (tz - z)^2 <= range * range
end

local function held(item, doer, equipped)
    if not (item and item:IsValid()) then return false end
    local inventory, gear = item.components.inventoryitem, item.components.equippable
    if not inventory or inventory:GetGrandOwner() ~= doer then return false end
    return not equipped or (gear and gear:IsEquipped() and inventory:IsHeldBy(doer))
end

local function eligible(c, doer, source, target, point)
    return not c.available or c.available(doer, source, target, point)
end

local function execute(ctx, c, act)
    local world = ctx:get("TheWorld")
    if not (world and world.ismastersim and act and player(act.doer)) then return false end
    local doer, item, target = act.doer, act.invobject, act.target
    local hp = doer.components and doer.components.health
    if hp and hp:IsDead() then return false end
    local scene, inventory = c.kind == "SCENE", c.kind == "INVENTORY"
    local source, point
    if scene then
        if item then return false end
        source = target
    else
        if not held(item, doer, c.kind == "EQUIPPED") then return false end
        source = item
    end
    if c.kind == "POINT" then
        point = act.GetActionPoint and act:GetActionPoint()
        if target or not point or not near(doer, nil, point, c.range) then return false end
    elseif inventory then
        if target then return false end
    elseif c.kind == "USEITEM" and target and target:IsValid() and target:HasTag("INLIMBO") then
        -- 背包内的物品不在场景中，验证最终持有者，不能用世界坐标判断距离。
        if not held(target, doer, false) then return false end
    elseif not (valid(target) and near(doer, target, nil, c.range)) then
        return false
    end
    if not source.components[c.component] or not eligible(c, doer, source, target, point) then return false end
    if c.guard and not c.guard(act) then return false end
    return c.perform(act)
end

-- 原生每个模组在同一 kind/component 上只有一个槽。合并候选以免后注册的覆盖前者。
local function collector(kind, entries)
    local function collect(source, doer, target, point, actions, right)
        if not player(doer) then return end
        for _, entry in ipairs(entries) do
            local c = entry.config
            if c.right == (right == true) and eligible(c, doer, source, target, point) then
                actions[#actions + 1] = entry.action
            end
        end
    end
    if kind == "SCENE" or kind == "INVENTORY" then
        return function(inst, doer, actions, right)
            -- Inventory:UseItemFromInvTile 在右键使用背包格时省略了 right 参数。
            if kind == "INVENTORY" and right == nil then right = true end
            collect(inst, doer, kind == "SCENE" and inst or nil, nil, actions, right)
        end
    elseif kind == "POINT" then
        return function(inst, doer, pos, actions, right)
            collect(inst, doer, nil, pos, actions, right)
        end
    end
    return function(inst, doer, target, actions, right)
        collect(inst, doer, target, nil, actions, right)
    end
end

local function handlers(ctx, c, code)
    local graphs = c.graphs
    if graphs == nil then
        graphs = {
            { graph = "wilson", state = "doshortaction" },
            { graph = "wilson_client", state = "doshortaction" },
        }
    end
    local install = {}
    for i, entry in ipairs(check.list(graphs, "action.graphs")) do
        check.type(entry, "table", "action.graph")
        local name = check.string(entry.graph, "action.graph.graph")
        install[i] = graph.handler(ctx, name, code, entry.state, entry.condition)
    end
    return install
end

local function prepare(ctx, c, groups, definitions)
    local code = check.id(c.id, "action.id"):upper()
    local actions = check.type(ctx:need("ACTIONS"), "table", "ACTIONS")
    assert(actions[code] == nil, "existing action " .. code)
    ctx:claim("action", code)
    check.string(c.label, "action.label")
    ctx:text({ "ACTIONS", code }, c.label) -- AddAction 写入文本，这里只做路径预检。
    if c.kind == nil then c.kind = "SCENE" end
    c.kind = check.string(c.kind, "action.kind"):upper()
    assert(kinds[c.kind], "invalid action.kind")
    check.id(c.component, "action.component")
    if c.right == nil then c.right = true end
    check.type(c.right, "boolean", "action.right")
    if c.invalid_hold_action ~= nil then check.type(c.invalid_hold_action, "boolean", "action.invalid_hold_action") end
    if c.priority ~= nil then check.number(c.priority, "action.priority") end
    if c.range == nil then c.range = 4 end
    check.number(c.range, "action.range", 0)
    if c.distance ~= nil then check.number(c.distance, "action.distance", 0, c.range) end
    if c.available ~= nil then check.type(c.available, "function", "action.available") end
    if c.guard ~= nil then check.type(c.guard, "function", "action.guard") end
    check.type(c.perform, "function", "action.perform")
    local install = handlers(ctx, c, code)
    local add, bind = ctx:api("AddAction"), ctx:api("AddComponentAction")
    local key = c.kind .. "/" .. c.component
    return function()
        local action = add(code, c.label, function(act) return execute(ctx, c, act) end)
        action.priority, action.rmb, action.distance = c.priority or 0, c.right, c.distance
        if c.invalid_hold_action ~= nil then action.invalid_hold_action = c.invalid_hold_action end
        definitions[c.id] = action
        local entries = groups[key] or {}
        entries[#entries + 1] = { action = action, config = c }
        if not groups[key] then
            groups[key] = entries
            bind(c.kind, c.component, collector(c.kind, entries))
        end
        for _, register in ipairs(install) do register() end
    end
end

local function adapter()
    local groups, definitions = {}, {}
    return {
        definitions = definitions,
        methods = methods(
            "id label kind component right priority distance range invalid_hold_action available guard perform graphs",
            { graph = "graphs" }),
        prepare = function(ctx, c) return prepare(ctx, c, groups, definitions) end,
    }
end

return { adapter = adapter }
