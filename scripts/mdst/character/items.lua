local check = require("mdst.check")

local function item_list(items, label)
    local list = {}
    for i, name in ipairs(check.list(items, label)) do
        list[i] = check.id(name, label .. "[" .. i .. "]")
    end
    return list
end

-- 兼容旧版的 { prefab = { atlas = ..., image = ... } }。
local function defaults(items)
    if items == nil then return nil end
    check.type(items, "table", "start_items")
    if type(next(items)) ~= "string" then
        return item_list(items, "start_items")
    end
    local names = {}
    for name, icon in pairs(items) do
        check.id(name, "start_items key")
        local label = "start_items." .. name
        check.type(icon, "table", label)
        check.string(icon.atlas, label .. ".atlas")
        check.string(icon.image, label .. ".image")
        names[#names + 1] = name
    end
    table.sort(names)
    return names, items
end

local function prepare(ctx, c, tuning)
    local default, icons = defaults(c.start_items)
    local modes = { DEFAULT = default }
    if c.start_items_by_mode ~= nil then
        for mode, items in pairs(check.type(c.start_items_by_mode, "table", "start_items_by_mode")) do
            local key = check.string(mode, "game mode"):upper()
            assert(not modes[key], "duplicate start items for " .. key)
            modes[key] = item_list(items, "start_items_by_mode." .. mode)
        end
    end

    -- 预加载依赖可去重，玩家的物品列表则必须保留顺序和重复项。
    local prefabs, seen, keys = {}, {}, {}
    local function include(list)
        for _, name in ipairs(list) do
            if not seen[name] then
                prefabs[#prefabs + 1] = name
                seen[name] = true
            end
        end
    end
    if c.player_prefabs ~= nil then include(item_list(c.player_prefabs, "player_prefabs")) end
    for key in pairs(modes) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do include(modes[key]) end

    local character = c.name:upper()
    local function register()
        if #keys == 0 then return end
        tuning.GAMEMODE_STARTING_ITEMS = tuning.GAMEMODE_STARTING_ITEMS or {}
        local target = tuning.GAMEMODE_STARTING_ITEMS
        for _, key in ipairs(keys) do
            target[key] = target[key] or {}
            target[key][character] = modes[key]
        end
        if icons then
            tuning.STARTING_ITEM_IMAGE_OVERRIDE = tuning.STARTING_ITEM_IMAGE_OVERRIDE or {}
            for name, icon in pairs(icons) do
                tuning.STARTING_ITEM_IMAGE_OVERRIDE[name] = icon
            end
        end
    end

    local function apply(inst)
        if #keys == 0 then return end
        local net = ctx:get("TheNet")
        local mode = net and net:GetServerGameMode() or "default"
        local target = tuning.GAMEMODE_STARTING_ITEMS
        local row = target[mode:upper()]
        local items = row and row[character] or target.DEFAULT and target.DEFAULT[character]
        if items then
            -- 交给 player_common 在新生时发放；读档不重复发放。
            inst.starting_inventory = {}
            for i, name in ipairs(items) do inst.starting_inventory[i] = name end
        end
    end

    return prefabs, register, apply
end

return prepare
