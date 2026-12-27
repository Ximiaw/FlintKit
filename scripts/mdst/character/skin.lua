local check = require("mdst.check")

local function skin_tags(tags, name)
    local result, seen = {}, {}
    local function add(tag)
        if not seen[tag] then
            result[#result + 1] = tag
            seen[tag] = true
        end
    end
    if tags ~= nil then
        for i, tag in ipairs(check.list(tags, "skin.tags")) do
            add(check.string(tag, "skin.tags[" .. i .. "]"))
        end
    end
    add(name:upper())
    add("CHARACTER")
    return result
end

local function prepare(ctx, c)
    if c.skin == false then return nil end
    local id = c.name .. "_none"
    ctx:claim("prefab", id)
    local create = ctx:need("CreatePrefabSkin")

    local info = {}
    if c.skin ~= nil then
        for key, value in pairs(check.type(c.skin, "table", "skin")) do info[key] = value end
    end
    if info.assets ~= nil then check.list(info.assets, "skin.assets") end
    if info.base_prefab == nil then info.base_prefab = c.name end
    check.id(info.base_prefab, "skin.base_prefab")
    info.type = "base"
    if info.tags ~= nil then info.skin_tags = info.tags end
    info.skin_tags = skin_tags(info.skin_tags, c.name)
    info.tags = nil
    for _, key in ipairs({ "skip_item_gen", "skip_giftable_gen" }) do
        if info[key] == nil then info[key] = true end
        check.type(info[key], "boolean", "skin." .. key)
    end

    local builds = { normal_skin = c.name, ghost_skin = "ghost_" .. c.name .. "_build" }
    if info.skins ~= nil then
        for kind, build in pairs(check.type(info.skins, "table", "skin.skins")) do
            check.string(kind, "skin.skins key")
            builds[kind] = check.string(build, "skin.skins." .. kind)
        end
    end
    info.skins = builds

    return function(register)
        if info.assets then ctx:assets(info.assets) end
        register(create(id, info))
    end
end

return prepare
