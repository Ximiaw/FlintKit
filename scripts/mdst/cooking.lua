local check = require("mdst.check")
local methods = require("mdst.methods")(
    "names tags cancook candry recipe cookers",
    { name = "names", cooker = "cookers" },
    { tag = "tags" }
)

local function prepare_ingredient(ctx, c)
    local add = ctx:api("AddIngredientValues")
    check.list(c.names, "names")
    assert(#c.names > 0, "ingredient needs names")
    for _, name in ipairs(c.names) do ctx:claim("ingredient", check.id(name, "ingredient")) end
    for tag, value in pairs(check.type(c.tags, "table", "tags")) do
        check.id(tag, "tag")
        check.number(value, tag)
    end
    if c.cancook ~= nil then check.type(c.cancook, "boolean", "cancook") end
    if c.candry ~= nil then check.type(c.candry, "boolean", "candry") end
    return function() add(c.names, c.tags, c.cancook, c.candry) end
end

local function prepare(ctx, c)
    if c.recipe == nil then return prepare_ingredient(ctx, c) end
    assert(c.names == nil and c.tags == nil, "declare ingredients separately")
    local recipe = check.type(c.recipe, "table", "recipe")
    local name = check.id(recipe.name, "recipe.name")
    check.type(recipe.test, "function", "recipe.test")
    for _, field in ipairs({ "priority", "weight", "cooktime", "health", "hunger", "sanity", "perishtime" }) do
        if recipe[field] ~= nil then check.number(recipe[field], "recipe." .. field) end
    end
    local add = ctx:api("AddCookerRecipe")
    local cookers = c.cookers
    if cookers == nil then cookers = { "cookpot" } end
    check.list(cookers, "cookers")
    assert(#cookers > 0, "empty cookers")
    for _, cooker in ipairs(cookers) do
        ctx:claim("dish in " .. check.id(cooker, "cooker"), name)
    end
    return function()
        for _, cooker in ipairs(cookers) do
            local entry = {}
            for k, v in pairs(recipe) do entry[k] = v end
            -- DST 768999 的 CalculateRecipe 在抽取产物时直接读取 weight。
            if entry.weight == nil then entry.weight = 1 end
            add(cooker, entry)
        end
    end
end

return { methods = methods, prepare = prepare }
