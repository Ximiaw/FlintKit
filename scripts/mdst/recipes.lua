local check = require("mdst.check")

local methods = {}

for _, field in ipairs({ "name", "kind", "ingredients", "tech", "config", "filters", "description" }) do
    methods["set_" .. field] = function(self, value)
        self.config[field] = value
        return self
    end
end

function methods:add_ingredient(name, amount, atlas, deconstruct, image)
    -- Config tables may be shared by several recipes.
    local list = {}
    if self.config.ingredients ~= nil then
        for i, item in ipairs(check.list(self.config.ingredients, "ingredients")) do
            list[i] = item
        end
    end
    list[#list + 1] = {
        type = name, amount = amount, atlas = atlas, deconstruct = deconstruct, image = image,
    }
    return self:set_ingredients(list)
end

local function ingredients_for(ctx, items)
    check.list(items, "ingredients")
    local result = {}
    local Ingredient
    for i, item in ipairs(items) do
        local field = "ingredients[" .. i .. "]"
        check.type(item, "table", field)
        check.string(item.type, field .. ".type")
        check.number(item.amount, field .. ".amount", 1)
        if type(item.GetImage) == "function" then
            -- Preserve the methods and resolved paths on native Ingredient instances.
            result[i] = item
        else
            if item.atlas ~= nil then check.string(item.atlas, field .. ".atlas") end
            if item.image ~= nil then check.string(item.image, field .. ".image") end
            if item.deconstruct ~= nil then check.type(item.deconstruct, "boolean", field .. ".deconstruct") end
            Ingredient = Ingredient or ctx:need("Ingredient")
            result[i] = Ingredient(item.type, item.amount, item.atlas, item.deconstruct, item.image)
        end
    end
    return result
end

local function tech_for(ctx, level)
    if level == nil then level = "NONE" end
    if type(level) == "string" then
        level = assert(ctx:need("TECH")[level], "unknown TECH." .. level)
    end
    return check.type(level, "table", "tech")
end

local function filters_for(list)
    local filters = {}
    if list ~= nil then
        for i, name in ipairs(check.list(list, "filters")) do
            filters[i] = check.string(name, "filters[" .. i .. "]"):upper()
        end
    end
    return filters
end

local function prepare(ctx, c)
    local name = check.id(c.name, "name")
    ctx:claim("recipe", name)
    local recipes = ctx:get("AllRecipes")
    assert(not recipes or not recipes[name], "recipe already registered: " .. name)
    local items = ingredients_for(ctx, c.ingredients)
    local kind = c.kind
    if kind == nil then kind = "standard" end
    if kind == "deconstruct" then
        assert(c.tech == nil and c.config == nil and c.filters == nil and c.description == nil,
            "deconstruct accepts only name and ingredients")
        local add = ctx:need("AddDeconstructRecipe")
        return function()
            add(name, items)
        end
    end

    assert(kind == "standard" or kind == "character", "unknown recipe kind")
    local tech = tech_for(ctx, c.tech)
    local filters = filters_for(c.filters)
    local config = {}
    if c.config ~= nil then
        for key, value in pairs(check.type(c.config, "table", "config")) do
            config[key] = value
        end
    end
    if config.product ~= nil then check.id(config.product, "config.product") end
    if config.numtogive ~= nil then
        check.number(config.numtogive, "config.numtogive", 1)
        assert(config.numtogive % 1 == 0, "config.numtogive must be an integer")
    end
    for _, key in ipairs({ "builder_tag", "builder_skill", "description", "nameoverride" }) do
        if config[key] ~= nil then check.string(config[key], "config." .. key) end
    end
    if kind == "character" then
        assert(config.builder_tag or config.builder_skill, "character recipe requires builder_tag or builder_skill")
    end
    if c.description ~= nil then
        check.string(c.description, "description")
        assert(config.description == nil, "choose either description or config.description")
        ctx:need("STRINGS")
        -- The UI otherwise looks up the product, which may belong to a different recipe.
        config.description = name
    end

    local add = ctx:need(kind == "character" and "AddCharacterRecipe" or "AddRecipe2")
    return function()
        if c.description ~= nil then
            ctx:strings({ "RECIPE_DESC", name:upper() }, c.description)
        end
        add(name, items, tech, config, filters)
    end
end

return { methods = methods, prepare = prepare }
