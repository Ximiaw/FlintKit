local check = require("mdst.check")

local methods = {}

for _, field in ipairs({ "name", "title", "index", "custom_pos" }) do
    methods["set_" .. field] = function(self, value)
        self.config[field] = value
        return self
    end
end

function methods:set_icon(atlas, image, image_size)
    self.config.atlas = atlas
    self.config.image = image
    self.config.image_size = image_size
    return self
end

local function prepare(ctx, c)
    local name = check.string(c.name, "name"):upper()
    ctx:claim("filter", name)
    local filters = ctx:get("CRAFTING_FILTERS")
    assert(not filters or not filters[name], "filter already registered: " .. name)
    assert(c.recipes == nil, "use recipe.filters to assign recipes")
    if type(c.atlas) ~= "function" then check.string(c.atlas, "atlas") end
    if type(c.image) ~= "function" then check.string(c.image, "image") end
    if c.image_size ~= nil then check.number(c.image_size, "image_size", 1) end
    if c.custom_pos ~= nil then check.type(c.custom_pos, "boolean", "custom_pos") end
    if c.index ~= nil then
        check.number(c.index, "index", 1)
        assert(c.index % 1 == 0, "index must be an integer")
    end
    if c.title ~= nil then
        check.string(c.title, "title")
        ctx:need("STRINGS")
    end

    local add = ctx:need("AddRecipeFilter")
    return function()
        if c.title ~= nil then
            ctx:strings({ "UI", "CRAFTING_FILTERS", name }, c.title)
        end
        -- AddRecipeFilter mutates its input, including the recipe index.
        add({
            name = name,
            atlas = c.atlas,
            image = c.image,
            image_size = c.image_size,
            custom_pos = c.custom_pos,
        }, c.index)
    end
end

return { methods = methods, prepare = prepare }
