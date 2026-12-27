local check = require("mdst.check")

local function prepare(ctx, c)
    local assets, maps, icons = {}, {}, {}
    assert(c.assets or c.minimap or c.inventory, "resources require assets, minimap or inventory")
    if c.assets ~= nil then
        for i, asset in ipairs(check.list(c.assets, "assets")) do
            assets[i] = check.type(asset, "table", "asset")
        end
    end
    if c.minimap ~= nil then
        ctx:need("AddMinimapAtlas")
        for i, path in ipairs(check.list(c.minimap, "minimap")) do
            maps[i] = check.string(path, "minimap path")
        end
    end
    local add_icon
    if c.inventory ~= nil then
        add_icon = ctx:need("RegisterInventoryItemAtlas")
        for i, icon in ipairs(check.list(c.inventory, "inventory")) do
            check.type(icon, "table", "icon")
            local image = check.string(icon.image, "image")
            ctx:claim("inventory image", image)
            icons[i] = { image = image, atlas = check.string(icon.atlas, "atlas") }
        end
    end
    return function()
        ctx:assets(assets)
        for _, path in ipairs(maps) do ctx:minimap(path) end
        for _, icon in ipairs(icons) do add_icon(icon.atlas, icon.image) end
    end
end

return { prepare = prepare }
