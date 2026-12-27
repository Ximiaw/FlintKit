-- 由引擎生成建筑落点预览，沿用应用的 PrefabFiles 注册路径。
local check = require("mdst.check")
local function prepare(ctx, c)
    ctx:claim("prefab", check.id(c.name, "placer.name"))
    for _, field in ipairs({ "bank", "build", "animation" }) do check.string(c[field], field) end
    if not ctx:get("MakePlacer") then ctx:module("prefabutil") end
    local make, register = ctx:api("MakePlacer"), ctx:registrar()
    return function() register(make(c.name, c.bank, c.build, c.animation)) end
end
return { prepare = prepare }
