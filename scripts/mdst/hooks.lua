local check = require("mdst.check")
local methods = require("mdst.methods")("kind side target fn")

local targeted = {
    prefab = "AddPrefabPostInit", component = "AddComponentPostInit",
    stategraph = "AddStategraphPostInit", recipe = "AddRecipePostInit",
    class = "AddClassPostConstruct", brain = "AddBrainPostInit",
}
local global = {
    any_prefab = "AddPrefabPostInitAny", any_recipe = "AddRecipePostInitAny",
    player = "AddPlayerPostInit", sim = "AddSimPostInit", game = "AddGamePostInit",
}

local function prepare(ctx, c)
    local kind = check.string(c.kind, "kind")
    local api = assert(targeted[kind] or global[kind], "unknown hook " .. kind)
    local add = ctx:api(api)
    local fn = check.type(c.fn, "function", "fn")
    if targeted[kind] then
        check.string(c.target, "target")
    else
        assert(c.target == nil, kind .. " does not accept target")
    end
    if c.side ~= nil then
        assert(kind == "prefab" or kind == "any_prefab" or kind == "player",
            "side requires an entity hook")
        assert(c.side == "master" or c.side == "client", "unknown side")
        fn = function(...)
            if ctx:need("TheWorld").ismastersim == (c.side == "master") then
                return c.fn(...)
            end
        end
    end
    return function()
        if targeted[kind] then add(c.target, fn) else add(fn) end
    end
end

return { methods = methods, prepare = prepare }
