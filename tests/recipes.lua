local test = require("tests.test")
local mdst = require("mdst")

local function setup()
    local calls = {}
    local env = {
        GLOBAL = { STRINGS = {}, TECH = { NONE = {}, SCIENCE_ONE = { SCIENCE = 1 } } },
        -- DST classes are callable tables.
        Ingredient = setmetatable({}, {
            __call = function(_, name, amount, atlas, deconstruct, image)
                return {
                    type = name, amount = amount, atlas = atlas, deconstruct = deconstruct, image = image,
                    GetImage = function(self) return self.image end,
                }
            end,
        }),
    }
    for _, api in ipairs({ "AddRecipeFilter", "AddRecipe2", "AddCharacterRecipe", "AddDeconstructRecipe" }) do
        env[api] = function(...)
            calls[#calls + 1] = { api = api, ... }
        end
    end
    return mdst.new(env), env, calls
end

test("filters register before recipes, with names normalized and separate description keys", function()
    local app, env, calls = setup()
    local list = { { type = "cutgrass", amount = 3 } }
    local config = { product = "rope", numtogive = 2, nounlock = false }
    app:recipes():new({ name = "mdst_rope", ingredients = list })
        :set_config(config)
        :set_description("编织绳索。")
        :set_filters({ "mdst", "REFINE" })
        :add_ingredient("mdst_fiber", 1, "atlas.xml", false, "fiber.tex")
        :finish()
    app:filters():new()
        :set_name("mdst")
        :set_title("工坊")
        :set_icon("atlas.xml", "workshop.tex", 64)
        :set_index(3)
        :set_custom_pos(false)
        :finish()
    assert(#calls == 0)
    app:finish()

    local filter, recipe = calls[1], calls[2]
    assert(#calls == 2 and filter.api == "AddRecipeFilter" and filter[2] == 3)
    assert(filter[1].name == "MDST" and filter[1].custom_pos == false and filter[1].image_size == 64)
    assert(env.GLOBAL.STRINGS.UI.CRAFTING_FILTERS.MDST == "工坊")
    assert(recipe.api == "AddRecipe2" and recipe[1] == "mdst_rope")
    assert(recipe[2][1].type == "cutgrass" and recipe[2][1].amount == 3)
    local fiber = recipe[2][2]
    assert(fiber.atlas == "atlas.xml" and fiber.deconstruct == false and fiber:GetImage() == "fiber.tex")
    assert(recipe[3] == env.GLOBAL.TECH.NONE)
    assert(recipe[4].product == "rope" and recipe[4].numtogive == 2 and recipe[4].nounlock == false)
    assert(recipe[4].description == "mdst_rope" and #list == 1 and config.description == nil)
    assert(env.GLOBAL.STRINGS.RECIPE_DESC.MDST_ROPE == "编织绳索。")
    assert(env.GLOBAL.STRINGS.RECIPE_DESC.ROPE == nil)
    assert(table.concat(recipe[5], ",") == "MDST,REFINE")
end)

test("character recipes accept native ingredients, tech names and raw recipe options", function()
    local app, env, calls = setup()
    local item = env.Ingredient("rocks", 2)
    env.Ingredient = nil
    app:recipes():new()
        :set_name("mdst_token")
        :set_kind("character")
        :set_config({ builder_tag = "artisan", description = "rocks" })
        :set_ingredients({ item })
        :set_tech("SCIENCE_ONE")
        :finish()
    app:finish()
    local recipe = calls[1]
    assert(recipe.api == "AddCharacterRecipe" and recipe[2][1] == item)
    assert(recipe[3] == env.GLOBAL.TECH.SCIENCE_ONE and recipe[4].builder_tag == "artisan")
    assert(recipe[4].description == "rocks" and not env.GLOBAL.STRINGS.RECIPE_DESC)
end)

test("deconstruction requires no crafting, tech or localization APIs", function()
    local app, env, calls = setup()
    env.AddRecipe2, env.GLOBAL.TECH, env.GLOBAL.STRINGS = nil, nil, nil
    app:recipes():new({
        kind = "deconstruct", name = "mdst_crate", ingredients = { { type = "boards", amount = 2 } },
    }):finish()
    app:finish()
    assert(calls[1].api == "AddDeconstructRecipe" and calls[1][1] == "mdst_crate")
    assert(calls[1][2][1].amount == 2)
end)

test("invalid recipes prevent earlier filter and string registration", function()
    for _, case in ipairs({
        { "ingredients[1].amount", { ingredients = { { type = "log", amount = 0 } } } },
        { "unknown TECH", { tech = "INVALID" } },
        { "builder_tag", { kind = "character" } },
        { "numtogive", { config = { numtogive = 1.5 } } },
        { "deconstruct", { kind = "deconstruct", tech = "NONE" } },
        { "config.description", { description = "文本", config = { description = "key" } } },
    }) do
        local app, env, calls = setup()
        app:filters():new({ name = "mdst", title = "工坊", image = "a.tex", atlas = "a.xml" }):finish()
        local data = case[2]
        data.name = "mdst_test"
        data.ingredients = data.ingredients or {}
        app:recipes():new(data):finish()
        test.raises(case[1], function() app:finish() end)
        assert(#calls == 0 and not env.GLOBAL.STRINGS.UI)
    end
end)

test("filter names are case insensitive and engine registrations are protected", function()
    local app, _, calls = setup()
    app:add("filters", { name = "mdst", atlas = "a.xml", image = "a.tex" })
    app:add("filters", { name = "MDST", atlas = "b.xml", image = "b.tex" })
    test.raises("duplicate filter MDST", function() app:finish() end)
    assert(#calls == 0)

    local env
    app, env, calls = setup()
    env.GLOBAL.CRAFTING_FILTERS = { TOOLS = {} }
    app:filters():new({ name = "tools", atlas = "a.xml", image = "a.tex" }):finish()
    test.raises("already registered", function() app:finish() end)
    assert(#calls == 0)

    app, env, calls = setup()
    env.GLOBAL.AllRecipes = { rope = {} }
    app:recipes():new({ name = "rope", ingredients = {} }):finish()
    test.raises("already registered", function() app:finish() end)
    assert(#calls == 0)
end)

test("engine functions receive a fresh filter definition, without mutating the source", function()
    local app, env = setup()
    local function atlas() return "icons.xml" end
    local function image() return "icon.tex" end
    local source = { name = "mdst_hidden", atlas = atlas, image = image, custom_pos = true }
    local registered
    env.AddRecipeFilter = function(def)
        registered = def
        def.recipes = {}
    end
    app:filters():new(source):finish()
    app:finish()
    assert(registered.atlas == atlas and registered.image == image and registered.custom_pos)
    assert(registered.name == "MDST_HIDDEN" and source.name == "mdst_hidden" and not source.recipes)
end)

test("filters reject unsupported assignments and invalid indices before registration", function()
    for _, case in ipairs({
        { "recipe.filters", { recipes = { "log" } } },
        { "index", { index = 1.5 } },
        { "image_size", { image_size = 0 } },
    }) do
        local app, _, calls = setup()
        local data = case[2]
        data.name, data.atlas, data.image = "MDST", "icons.xml", "icon.tex"
        app:filters():new(data):finish()
        test.raises(case[1], function() app:finish() end)
        assert(#calls == 0)
    end
end)
