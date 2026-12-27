local kit = require("tests.kit")
local test = require("tests.test")
local Trial = require("fk_relics.boss.trial")
local Chain = kit("chain")
local root = os.getenv("MDST_EXAMPLE") or "examples/archive"

local function run(path, env)
    local file = root .. "/" .. path .. ".lua"
    if setfenv then return setfenv(assert(loadfile(file)), env)() end
    return assert(loadfile(file, "t", env))()
end

test("archive: standalone mod registers the encounter and amulet without any altar", function()
    local info, hooks = {}, {}
    run("modinfo", info)
    assert(info.all_clients_require_mod and info.configuration_options[1].name == "hints")
    local function noop() end
    local equip = {
        SetOnEquip = function(t, fn) t.put = fn end,
        SetOnUnequip = function(t, fn) t.take = fn end,
    }
    local item = {
        entity = { AddTransform = noop, AddAnimState = noop, AddNetwork = noop, SetPristine = noop },
        AnimState = { SetBank = noop, SetBuild = noop, PlayAnimation = noop, SetMultColour = noop },
        components = { inspectable = {}, inventoryitem = {}, equippable = equip }, AddComponent = noop,
    }
    local env = {
        require = require,
        GLOBAL = {
            STRINGS = {}, EQUIPSLOTS = { BODY = "body" }, TheWorld = { ismastersim = true },
            CreateEntity = function() return item end, MakeInventoryPhysics = noop,
        },
        Prefab = function(id, fn) return { name = id, fn = fn } end,
        AddPrefabPostInit = function(id, fn) hooks[id] = fn end,
        GetModConfigData = function(key)
            if key == "hints" then return false end
            return require("tests.style")(key)
        end,
    }
    env.env = env
    run("modmain", env)
    assert(hooks.archive_orchestrina_main and not hooks.forest and env.PrefabFiles[1] == "fk_archive_trial")
    local prefabs = {}
    for _, prefab in ipairs({ run("scripts/prefabs/fk_archive_trial", env) }) do prefabs[prefab.name] = prefab end
    assert(prefabs.fk_archive_segment and not prefabs.fk_altar)
    assert(prefabs.fk_archive_heart.fn() == item and item.components.inventoryitem.imagename == "yellowamulet")
    assert(equip.equipslot == "body" and equip.walkspeedmult == 1.1 and equip.dapperness == .05)
    local owner = { AnimState = {
        OverrideSymbol = function(t, _, _, symbol) t.symbol = symbol end,
        ClearOverrideSymbol = function(t) t.symbol = nil end,
    } }
    equip.put(item, owner)
    assert(owner.AnimState.symbol == "yellowamulet")
    equip.take(item, owner)
    assert(not owner.AnimState.symbol)
end)

test("archive: cumulative tiers, guaranteed drops and cascading groups", function()
    local c = Chain.new()
    local trial = Trial.new(c)
    local points = trial:record(c, { matches = { { count = 4 }, { count = 3 } }, removed = 8 }, true)
    assert(points == 4)
    for score, count in pairs({ [0] = 7, [7] = 7, [8] = 9, [15] = 9, [16] = 10, [23] = 10, [24] = 11 }) do
        trial.score = score
        local loot = trial:loot(0, true)
        assert(#loot == count and loot[7] == "fk_archive_heart")
        assert(#trial:loot(0, false) == 0)
    end
    trial.score = 24
    local _, stages = trial:record(Chain.load({ parts = {} }), { matches = {}, removed = 151 }, false)
    assert(stages == 3 and #trial:loot(stages, true) == 17)
end)

test("archive: saved checkpoints own their colors and reject invalid counters or earlier phases", function()
    local c = Chain.new()
    local trial = Trial.new(c)
    local saved = trial:save()
    saved.checkpoint.parts[1].hp = 1
    assert(trial:rollback().parts[1].hp == 500)
    local function reject(field, value, message)
        local invalid = trial:save()
        invalid[field] = value
        test.raises(message or field, function() Trial.load(c, invalid) end)
    end
    reject("rage", 3)
    reject("bank", 5)
    reject("score", .5, "counters")
    for _, field in ipairs({ "checkpoint", "bank", "score", "rage" }) do reject(field, nil) end
    for _ = 1, 50 do c:kill(1) end
    test.raises("checkpoint", function() Trial.load(c, saved) end)
end)
