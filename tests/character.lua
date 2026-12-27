local test = require("tests.test")
local mdst = require("mdst")

local function fixture()
    local records = {}
    local env = {
        GLOBAL = {
            STRINGS = {},
            TUNING = { WILSON_HEALTH = 150, WILSON_HUNGER = 150, WILSON_SANITY = 200 },
            CreatePrefabSkin = function(name, data) return { name = name, info = data } end,
        },
        AddModCharacter = function(name, gender, modes)
            records.character = { name = name, gender = gender, modes = modes }
        end,
        AddMinimapAtlas = function(path) records.atlas = path end,
        require = function(module)
            assert(module == "prefabs/player_common")
            return function(name, prefabs, assets, common, master)
                return { name = name, prefabs = prefabs, assets = assets, common = common, master = master }
            end
        end,
    }
    return env, records
end

local function collect(records)
    for _, prefab in ipairs({ mdst.export("test_people") }) do records[prefab.name] = prefab end
end

local function player()
    local function set(component, value) component.value = value end
    local inst = {
        tags = {}, events = {}, MiniMapEntity = { SetIcon = set },
        components = {
            health = { SetMaxHealth = set }, hunger = { SetMax = set }, sanity = { SetMax = set },
            combat = {}, locomotor = {},
        },
    }
    function inst:AddTag(name) self.tags[name] = true end
    function inst:HasTag(name) return self.tags[name] end
    function inst:ListenForEvent(name, fn)
        assert(not self.events[name])
        self.events[name] = fn
    end
    return inst
end

test("character: missing prefab file prevents character and skin registration", function()
    local env, records = fixture()
    local app = mdst.new(env):add("character", { name = "ember", start_items = { "twigs" } })
    test.raises("prefab_file", function() app:finish() end)
    assert(not next(records) and not next(env.GLOBAL.STRINGS) and not env.GLOBAL.TUNING.GAMEMODE_STARTING_ITEMS)
end)

test("character: baseline behavior works without optional setters", function()
    local env, records = fixture()
    mdst.new(env):prefab_file("test_people"):character()
        :new({ name = "ember", status = { health = 180 } }):finish():finish()
    collect(records)
    assert(records.character.gender == "NEUTRAL" and records.character.name == "ember")
    assert(records.ember_none.info.skins.normal_skin == "ember")
    assert(records.ember_none.info.skins.ghost_skin == "ghost_ember_build")
    assert(records.ember_none.info.skip_item_gen and records.ember_none.info.skip_giftable_gen)
    local inst = player()
    records.ember.common(inst)
    records.ember.master(inst)
    local components = inst.components
    assert(inst.tags.ember and inst.starting_inventory == nil)
    assert(components.health.value == 180 and components.hunger.value == 150 and components.sanity.value == 200)
    assert(env.GLOBAL.TUNING.EMBER_SANITY == 200)
    assert(next(inst.events) == nil and next(components.combat) == nil)
end)

test("character: builder chain, skin settings and callback arguments", function()
    local env, records = fixture()
    local tags, skins, modes = { "EMBER", "EXTRA" }, { normal_skin = "initial" }, { "survival" }
    local args, portrait, asset, animation = {}, {}, {}, {}
    mdst.new(env, args):prefab_file("test_people"):character():new({ skin = { skins = skins } })
        :set_skin_tags(tags):set_info("ember", "FEMALE", modes):set_monicker("余烬")
        :set_profile({ title = "巡夜人", description = "夜间巡逻", quote = "快亮了。" })
        :set_mini_map_icon("images/ember.xml", "spark.png")
        :set_status(120, 130, 140):set_tags({ "night" })
        :set_assets({ portrait }):set_player_assets({ asset }):set_skin_assets({ animation })
        :set_skin_base_prefab("ember"):set_skin_normal("ember_a"):set_skin_ghost("spirit")
        :set_skin({ custom_skin = "ember_alt" }, true)
        :set_skip_item_gen(false):set_skip_giftable_gen(false)
        :set_player_common_postinit(function(inst, c, a)
            assert(a == args and c.name == "ember" and inst.tags.night)
            inst.common = true
        end)
        :set_player_master_postinit(function(inst, c, a)
            assert(a == args and c.name == "ember" and inst.components.sanity.value == 140)
            inst.master = true
        end)
        :finish():finish()
    collect(records)
    local info = records.ember_none.info
    assert(info.skins.normal_skin == "ember_a" and info.skins.ghost_skin == "spirit")
    assert(info.skins.custom_skin == "ember_alt" and skins.normal_skin == "initial")
    assert(info.skip_item_gen == false and info.skip_giftable_gen == false)
    assert(info.type == "base" and info.base_prefab == "ember")
    assert(table.concat(info.skin_tags, ",") == "EMBER,EXTRA,CHARACTER" and #tags == 2)
    assert(env.Assets[1] == portrait and env.Assets[2] == animation and records.ember.assets[1] == asset)
    assert(records.atlas == "images/ember.xml" and records.character.modes[1] == modes[1])
    local strings = env.GLOBAL.STRINGS
    assert(strings.NAMES.EMBER == "余烬" and strings.CHARACTER_NAMES.ember == "余烬")
    assert(strings.CHARACTER_TITLES.ember == "巡夜人" and strings.CHARACTER_QUOTES.ember == "快亮了。")
    local inst = player()
    records.ember.common(inst)
    assert(inst.MiniMapEntity.value == "spark.png" and inst.common and not inst.master)
    records.ember.master(inst)
    assert(inst.master)
end)

test("character: use starting_inventory with mode overrides, repeats, dependencies and separate spawns", function()
    local env, records = fixture()
    mdst.new(env):prefab_file("test_people"):character():new({ name = "ember", skin = false })
        :set_player_prefabs({ "spark", "twigs" })
        :set_start_items({ "twigs", "flint", "twigs" })
        :set_start_items_by_mode({ endless = { "axe" } })
        :finish():finish()
    collect(records)
    assert(records.ember_none == nil)
    assert(table.concat(records.ember.prefabs, ",") == "spark,twigs,flint,axe")
    local modes = env.GLOBAL.TUNING.GAMEMODE_STARTING_ITEMS
    assert(modes.ENDLESS.EMBER[1] == "axe")
    for _, mode in ipairs({ "survival", "endless", "default" }) do
        env.GLOBAL.TheNet = { GetServerGameMode = function() return mode end }
        local inst = player()
        records.ember.master(inst)
        assert(table.concat(inst.starting_inventory, ",") == (mode == "endless" and "axe" or "twigs,flint,twigs"))
        inst.starting_inventory[1] = nil
        assert(modes.DEFAULT.EMBER[1] == "twigs")
    end
end)

test("character: reject unordered start items before publishing the character", function()
    local env, records = fixture()
    local app = mdst.new(env):prefab_file("test_people")
    app:character():new({ name = "ember" }):set_start_items({ foo = { atlas = "a", image = "b" } }):finish()
    test.raises("start_items", function() app:finish() end)
    assert(not env.PrefabFiles and not next(records) and not env.GLOBAL.TUNING.GAMEMODE_STARTING_ITEMS)
end)

test("character: combat zeroes, area predicate and ghost events preserve load hooks", function()
    local env, records = fixture()
    local inst, target, args = player(), {}, {}
    local original = function() end
    inst.OnLoad, inst.OnNewSpawn = original, original
    local combat, locomotor = inst.components.combat, inst.components.locomotor
    function combat:SetDefaultDamage(n) self.damage = n end
    function combat:SetAttackPeriod(n) self.period = n end
    function combat:SetRange(attack, hit) self.attack, self.hit = attack, hit end
    function combat:EnableAreaDamage(on) self.area = on end
    function combat:SetAreaDamage(range, percent, fn) self.range, self.percent, self.check = range, percent, fn end
    function locomotor:SetExternalSpeedMultiplier(owner, key, mul)
        assert(owner == inst)
        self.key, self.mul = key, mul
    end
    function locomotor:RemoveExternalSpeedMultiplier(owner, key)
        assert(owner == inst and key == self.key)
        self.mul = nil
    end
    mdst.new(env, args):prefab_file("test_people"):character():new({ name = "ember" })
        :set_combat_bonus(8):set_combat_mul(0):set_combat_hand(4):set_combat_frequency(0.6)
        :set_combat_range(3):set_aoe_enable(false)
        :set_combat_aoe(4, 0, function(candidate, attacker, c, a)
            assert(attacker == inst and a == args and c.name == "ember")
            return candidate == target
        end)
        :set_ghost_speed_mul(1.4):finish():finish()
    collect(records)
    records.ember.master(inst)
    assert(combat.damagemultiplier == 0 and combat.damagebonus == 8 and combat.damage == 4)
    assert(combat.period == 0.6 and combat.attack == 3 and combat.hit == 3)
    assert(combat.area == false and combat.range == 4 and combat.percent == 0)
    assert(combat.check(target, inst) and not combat.check({}, inst))
    assert(inst.OnLoad == original and inst.OnNewSpawn == original)
    inst.events.ms_becameghost(inst)
    assert(locomotor.mul == 1.4)
    inst.events.ms_respawnedfromghost(inst)
    assert(locomotor.mul == nil)
end)

test("character: validate nested options and reserve the skin id before registration", function()
    for field, config in pairs({
        ["combat.frequency"] = { combat = { frequency = 0 } },
        ["status.health"] = { status = { health = -2 } },
        ["skin.skip_item_gen"] = { skin = { skip_item_gen = "no" } },
        ["skin.tags"] = { skin = { tags = false } },
        ["start_items"] = { start_items = { 123 } },
    }) do
        local env, records = fixture()
        local app = mdst.new(env):prefab_file("test_people")
        app:character():new(config):set_info("ember"):finish()
        test.raises(field, function() app:finish() end)
        assert(next(records) == nil and next(env.GLOBAL.STRINGS) == nil)
    end
    local env, records = fixture()
    local app = mdst.new(env):prefab_file("test_people")
    app:character():new({ name = "ember" }):finish()
    app:character():new({ name = "ember_none" }):finish()
    test.raises("ember_none", function() app:finish() end)
    assert(next(records) == nil)
end)

test("character: export both prefabs through a single deferred prefab file", function()
    local env, records = fixture()
    local app = mdst.new(env):prefab_file("ember_characters")
    app:add("character", { name = "ember" }):prepare()
    assert(not env.PrefabFiles and not records.character)
    app:finish()
    local character, skin = mdst.export("ember_characters")
    assert(env.PrefabFiles[1] == "ember_characters" and records.character.name == "ember")
    assert(character.name == "ember" and skin.name == "ember_none")
end)
