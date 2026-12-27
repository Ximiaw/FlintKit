local test = require("tests.test")
local root = os.getenv("MDST_EXAMPLE") or "examples/relics"

local function run(path, env)
    local file = root .. "/" .. path .. ".lua"
    if setfenv then return setfenv(assert(loadfile(file)), env)() end
    return assert(loadfile(file, "t", env))()
end

local function load_mod(options, create)
    local hooks, prefabs, recipe = {}, {}
    local G = { EQUIPSLOTS = { BODY = "body" }, MakeInventoryPhysics = function() end,
        STRINGS = {}, TECH = { SCIENCE_ONE = {} }, CreateEntity = create or function() end }
    G.Asset = function(kind, path) return { type = kind, file = path } end
    local env = {
        GLOBAL = G,
        require = function(name)
            if name ~= "prefabutil" then return require(name) end
            G.MakePlacer = function(id, bank, build, anim)
                assert(bank == build and anim == "idle_activate")
                return { name = id }
            end
        end,
        GetModConfigData = function(key)
            if key == "api_style" then return require("tests.style")(key) end
            return options[key]
        end,
        Prefab = function(id, fn) return { name = id, fn = fn } end,
        AddPrefabPostInit = function(id, fn) hooks[id] = fn end,
        AddComponentPostInit = function() end,
        AddPlayerPostInit = function() end,
        Ingredient = function(id, amount) return { type = id, amount = amount } end,
        AddRecipe2 = function(id, items, tech, config)
            assert(id == "fk_altar" and #items == 3 and tech == G.TECH.SCIENCE_ONE)
            recipe = config
        end,
    }
    env.env = env
    run("modmain", env)
    if env.PrefabFiles then
        assert(#env.PrefabFiles == 1 and env.PrefabFiles[1] == "fk_relics")
        for _, prefab in ipairs({ run("scripts/prefabs/fk_relics", { require = require }) }) do
            assert(not prefabs[prefab.name])
            prefabs[prefab.name] = prefab
        end
    end
    return G, hooks, prefabs, recipe
end

test("relics: packaged mod loads all seven rules on forest master only", function()
    local info = {}
    run("modinfo", info)
    assert(info.all_clients_require_mod and info.dst_compatible and #info.configuration_options == 4)
    local G, hooks, prefabs, recipe = load_mod({})
    assert(hooks.archive_orchestrina_main and prefabs.fk_archive_segment and prefabs.fk_altar)
    assert(recipe.placer == "fk_altar_placer" and prefabs[recipe.placer])
    local world = { ismastersim = false, components = {}, HasTag = function(_, tag) return tag == "forest" end }
    G.TheWorld = world
    assert(recipe.testfn() and recipe.canbuild())
    function world:AddComponent(id)
        assert(id == "fk_regimes" and self.ismastersim)
        local class = require("components/" .. id)
        assert(type(class) == "table")
        self.components[id] = class(self)
    end
    hooks.forest(world)
    assert(not world.components.fk_regimes)
    world.ismastersim = true
    hooks.forest(world)
    for _, id in ipairs({"volcano", "frost", "storm", "day", "night", "moon", "life"}) do
        assert(world.components.fk_regimes:CanSet(id))
    end
    world.HasTag = function() return false end
    assert(not recipe.testfn() and not recipe.canbuild())
end)

test("relics: both mod switches work independently", function()
    local _, hooks, prefabs, recipe = load_mod({ rituals = false })
    assert(hooks.archive_orchestrina_main and prefabs.fk_archive_segment and not hooks.forest and not recipe)
    _, hooks, prefabs, recipe = load_mod({ boss = false })
    assert(not hooks.archive_orchestrina_main and not prefabs.fk_archive_segment and hooks.forest and recipe)
    _, hooks, prefabs, recipe = load_mod({ boss = false, rituals = false })
    assert(not next(hooks) and not next(prefabs) and not recipe)
end)

test("relics: only players can trade, repeat and unknown gifts never change the world", function()
    local function noop() end
    local trader = {
        SetAcceptTest = function(self, fn) self.accepts = fn end,
        SetOnAccept = function(self, fn) self.apply = fn end,
        SetOnRefuse = function(self, fn) self.refuse = fn end,
    }
    local world = { ismastersim = true, components = {}, PushEvent = noop }
    local definitions = { day = {}, night = {}, moon = {}, life = {}, volcano = {}, storm = {}, frost = {} }
    local controller = require("components/fk_regimes")(world)
    controller:Configure(definitions, noop)
    world.components.fk_regimes = controller
    local inst = {
        ListenForEvent = noop, AddTag = noop, AddComponent = noop,
        entity = { AddTransform = noop, AddNetwork = noop, AddAnimState = noop, SetPristine = noop },
        AnimState = { SetMultColour = noop, SetBank = noop, SetBuild = noop, PlayAnimation = noop },
        components = {
            inspectable = {}, trader = trader,
            workable = { SetWorkAction = noop, SetWorkLeft = noop, SetOnFinishCallback = noop },
        },
    }
    local G, _, prefabs = load_mod({ boss = false }, function() return inst end)
    G.TheWorld, G.ACTIONS, G.TheNet = world, { HAMMER = {} }, { Announce = noop }
    G.MakeObstaclePhysics = noop
    assert(prefabs.fk_altar.fn() == inst)
    local player = { HasTag = function(self, tag) return self[tag] end, player = true }
    local function offer(prefab)
        local item = { prefab = prefab }
        if not trader.accepts(inst, item, player) then return false end
        trader.apply(inst, player, item)
        return true
    end
    assert(not offer("flint") and not offer("rocks"))
    player.player = false
    assert(not offer("redgem"))
    player.player, player.playerghost = true, true
    assert(not offer("redgem"))
    player.playerghost = nil
    for gem, mode in pairs({
        redgem = "volcano", bluegem = "frost", orangegem = "storm", yellowgem = "day",
        purplegem = "night", opalpreciousgem = "moon", greengem = "life",
    }) do
        assert(offer(gem) and world.fk_regime == mode)
        assert(not offer(gem) and not offer("rocks") and world.fk_regime == mode)
    end
    assert(offer("flint") and not world.fk_regime and not offer("flint"))
end)
