-- 同一个虚拟机同时加载两个新项目，确保 require 路径和导出批次独立。
local root = assert(arg[1])
package.path = root .. "/alpha/scripts/?.lua;" .. root .. "/bravo/scripts/?.lua"
package.loaded.mdst = {}
for _, slug in ipairs({ "alpha", "bravo" }) do
    local path = root .. "/" .. slug .. "/modmain.lua"
    for _, style in ipairs({ "table", "chain" }) do
        local count = 0
        local env = {
            GLOBAL = { TECH = { NONE = {} }, STRINGS = {} },
            GetModConfigData = function() return style end, require = require,
            Ingredient = function(name, n) return { type = name, amount = n } end,
            AddRecipe2 = function(id, costs, _, cfg, filters)
                assert(id == slug .. "_rope" and costs[1].amount == 2 and costs[2].type == "cutgrass")
                assert(cfg.product == "rope" and filters[1] == "REFINE")
                count = count + 1
            end,
        }
        env.env = env
        if setfenv then setfenv(assert(loadfile(path)), env)()
        else assert(loadfile(path, "t", env))() end
        assert(count == 1)
    end
    local kit = require(slug .. "_kit")
    local app = kit.new({})
    require(slug .. "_kit.gameplay")(app)
    require(slug .. "_kit.adventure")(app)
    require(slug .. "_kit.foundations")(app)
    local function prefab(id) return id end
    local batch = kit.new({ Prefab = prefab }):prefab_file("same")
    batch:add("prefabs", { prefab_name = slug, factory = prefab }):finish()
end
assert(require("alpha_kit").export("same") == "alpha")
assert(require("bravo_kit").export("same") == "bravo")
print("isolated starter projects: OK")
