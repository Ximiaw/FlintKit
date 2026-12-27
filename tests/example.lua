local test = require("tests.test")
local root = os.getenv("MDST_EXAMPLE") or "examples/workshop"

-- Execute the real entry files in separate Lua environments, as DST does.
local function run(path, env)
    local file = root .. "/" .. path .. ".lua"
    if setfenv then return setfenv(assert(loadfile(file)), env)() end
    return assert(loadfile(file, "t", env))()
end

local function create()
    local state, inst = {}, { entity = {}, components = {} }
    function inst.entity.AddTransform() inst.transform = true end
    function inst.entity.AddNetwork() inst.network = true end
    function inst.entity.SetPristine() inst.pristine = true end
    function inst.entity.AddAnimState() inst.AnimState = state end
    function state:SetBank(bank) self.bank = bank end
    function state:SetBuild(build) self.build = build end
    function state:PlayAnimation(anim) self.anim = anim end
    function state:SetMultColour(...) self.tint = { ... } end
    function inst:AddComponent(name)
        assert(self.pristine)
        self.components[name] = {}
    end
    return inst
end

test("workshop package loads, registers, and spawns on both sides", function()
    local info, recipe = {}
    run("modinfo", info)
    assert(info.dst_compatible and info.all_clients_require_mod and info.api_version == 10)
    local option = info.configuration_options[1]
    local env = {
        require = require,
        GLOBAL = { STRINGS = {}, CreateEntity = create, TECH = { NONE = {} } },
        TUNING = { STACK_SIZE_SMALLITEM = 40 },
        GetModConfigData = function(key)
            if key == option.name then return option.options[2].data end
            return require("tests.style")(key)
        end,
        Prefab = function(id, fn, _, deps) return { name = id, fn = fn, deps = deps } end,
        MakeInventoryPhysics = function(inst) inst.physics = true end,
        Ingredient = function(name, count) return { type = name, amount = count } end,
        AddRecipe2 = function(name, items, tech, config, filters)
            assert(not recipe and items[1].type == "flint" and items[1].amount == 2)
            assert(config.numtogive == 2 and filters[1] == "REFINE" and tech)
            recipe = name
        end,
    }
    env.env = env
    run("modmain", env)
    assert(#env.PrefabFiles == 1 and recipe == "mdst_waystone")
    local item = run("scripts/prefabs/" .. env.PrefabFiles[1], { require = require })
    assert(item.name == recipe and item.deps[1] == "flint")
    local strings = env.GLOBAL.STRINGS
    assert(strings.NAMES[recipe:upper()] and strings.RECIPE_DESC[recipe:upper()])
    env.GLOBAL.TheWorld = { ismastersim = false }
    local client = item.fn()
    assert(client.pristine and client.physics and client.network and client.transform)
    assert(client.AnimState.tint[2] == 1 and next(client.components) == nil)
    env.GLOBAL.TheWorld = { ismastersim = true }
    local server = item.fn()
    assert(server.components.stackable.maxsize == 40)
    assert(server.components.inventoryitem.imagename == "flint")
end)
