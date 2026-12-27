local test = require("tests.test")
local mdst = require("mdst")

local function entity()
    local inst = { entity = {}, components = {}, events = {} }
    local function event(name)
        inst.events[#inst.events + 1] = name
    end

    function inst.entity:AddTransform() event("transform") end
    function inst.entity:AddSoundEmitter() event("sound") end
    function inst.entity:AddNetwork() event("network") end
    function inst.entity:SetPristine() event("pristine") end
    function inst.entity:AddAnimState()
        event("anim")
        inst.AnimState = {}
        function inst.AnimState:SetBank(bank) self.bank = bank end
        function inst.AnimState:SetBuild(build) self.build = build end
        function inst.AnimState:PlayAnimation(animation, loop)
            self.animation, self.loop = animation, loop
        end
    end
    function inst:AddTag(name) event("tag:" .. name) end
    function inst:AddComponent(name)
        assert(self == inst and not self.components[name])
        event(name)
        local component = {}
        if name == "equippable" then
            function component:SetOnEquip(f) self.equip = f end
            function component:SetOnUnequip(f) self.unequip = f end
        end
        self.components[name] = component
    end
    return inst
end

local function fixture()
    local records = {}
    local env = {
        GLOBAL = { STRINGS = {}, CreateEntity = entity },
        Prefab = function(id, fn, assets, deps)
            return { id = id, fn = fn, assets = assets, deps = deps }
        end,
        RegisterPrefabs = function(prefab)
            records[prefab.id] = prefab
        end,
        MakeInventoryPhysics = function(inst)
            inst.events[#inst.events + 1] = "physics"
        end,
    }
    return env, records
end

test("prefabs: run common work before pristine, then master work only on the server", function()
    local env, records = fixture()
    local args, asset = {}, {}
    local app = mdst.new(env, args)
    local components = { "inventoryitem" }
    app:prefabs():new()
        :set_prefab_name("demo_pin")
        :set_info("别针", "用来固定衣角。")
        :set_assets({ asset })
        :set_prefabs({ "demo_dust" })
        :set_banks("pin")
        :set_build("pin_green")
        :set_animation("idle", false)
        :set_sound_emitter(true)
        :set_tags({ "metal" })
        :set_component(components)
        :set_component({ "inspectable" })
        :set_inventory_item_atlas_name("images/pin.xml")
        :set_common_postinit(function(inst, c, a)
            assert(c.prefab_name == "demo_pin" and a == args)
            inst:AddTag("common")
        end)
        :set_fn(function(inst, c, a)
            assert(c.name == "别针" and a == args and inst.components.inspectable)
            inst:AddTag("master")
        end)
        :finish()
    app:finish()
    local prefab = records.demo_pin
    local strings = env.GLOBAL.STRINGS
    assert(strings.NAMES.DEMO_PIN == "别针")
    assert(strings.CHARACTERS.GENERIC.DESCRIBE.DEMO_PIN == "用来固定衣角。")
    assert(prefab.assets[1] == asset and prefab.deps[1] == "demo_dust" and #components == 1)
    env.GLOBAL.TheWorld = { ismastersim = false }
    local client = prefab.fn()
    local common = "transform,anim,sound,network,tag:metal,tag:common,pristine"
    assert(table.concat(client.events, ",") == common)
    assert(client.AnimState.bank == "pin" and client.AnimState.build == "pin_green")
    assert(client.AnimState.animation == "idle" and client.AnimState.loop == false)
    env.GLOBAL.TheWorld = { ismastersim = true }
    local host = prefab.fn()
    assert(table.concat(host.events, ",") == common .. ",inventoryitem,inspectable,tag:master")
    assert(host.components.inventoryitem.atlasname == "images/pin.xml")
    assert(not client.components.inventoryitem and host ~= client)
end)

test("prefabs: build equippables and configure each component once", function()
    local env, records = fixture()
    local args = { speed = 1.2 }
    local app = mdst.new(env, args)
    local function equip(inst, owner) owner.wearing = inst end
    local function unequip(_, owner) owner.wearing = nil end
    app:prefabs():new({ prefab_name = "demo_ring" })
        :set_info("指环")
        :set_inventory_item("ring.xml", "ring")
        :set_equippable("hands", equip, unequip)
        :add_component("equippable", function(component, inst, c, a)
            assert(component == inst.components.equippable and c.name == "指环")
            component.walkspeedmult = a.speed
        end)
        :add_component("tool")
        :finish()
    app:finish()
    assert(env.GLOBAL.STRINGS.NAMES.DEMO_RING == "指环")
    env.GLOBAL.TheWorld = { ismastersim = true }
    local inst = records.demo_ring.fn()
    assert(table.concat(inst.events, ",") ==
        "transform,anim,network,physics,pristine,inspectable,inventoryitem,equippable,tool")
    local item = inst.components.inventoryitem
    assert(item.atlasname == "ring.xml" and item.imagename == "ring")
    local equipment, owner = inst.components.equippable, {}
    assert(equipment.equipslot == "hands" and equipment.walkspeedmult == args.speed)
    equipment.equip(inst, owner)
    assert(owner.wearing == inst)
    equipment.unequip(inst, owner)
    assert(owner.wearing == nil)
end)

test("prefabs: honor disabled entity features and support unwrapped custom factories", function()
    local env, records = fixture()
    local app = mdst.new(env)
    local function raw() return "custom" end
    app:prefabs():new({ prefab_name = "demo_blank" })
        :set_transform(false):set_anim_state(false):set_network(false)
        :finish()
    app:prefabs():new({ prefab_name = "demo_custom", fn = raw, describe = "定制。" }):finish()
    app:finish()
    env.GLOBAL.TheWorld = { ismastersim = true }
    assert(#records.demo_blank.fn().events == 0)
    assert(records.demo_custom.fn == raw and raw() == "custom")
    assert(env.GLOBAL.STRINGS.CHARACTERS.GENERIC.DESCRIBE.DEMO_CUSTOM == "定制。")
end)

test("prefabs: reject inconsistent definitions before registration", function()
    local function reject(message, config)
        local env, records = fixture()
        local app = mdst.new(env)
        app:prefabs():new({ prefab_name = "demo_valid" }):finish()
        config.prefab_name = "demo_invalid"
        app:prefabs():new(config):finish()
        test.raises(message, function() app:finish() end)
        assert(next(records) == nil)
    end
    reject("anim_state", { anim_state = false, build = "pin" })
    reject("duplicate component", { component = { "tool", "tool" } })
    reject("transform", { inventory_item = true, transform = false })
    reject("equippable.on_equip", { equippable = { on_equip = false } })
    reject("component[1].init", { component = { { name = "tool", init = 34 } } })
    reject("postinit", { fn = entity, master_postinit = entity })
    reject("component", { fn = entity, component = { "inspectable" } })
end)

test("prefabs: preflight dependencies and allow a standalone factory without CreateEntity", function()
    local env, records = fixture()
    env.MakeInventoryPhysics = nil
    local app = mdst.new(env)
    app:prefabs():new({ prefab_name = "demo_item" }):set_equippable():finish()
    test.raises("MakeInventoryPhysics", function() app:finish() end)
    assert(next(records) == nil)

    env.GLOBAL.CreateEntity = nil
    env.GLOBAL.STRINGS = nil
    local other = mdst.new(env)
    other:prefabs():new({ prefab_name = "demo_factory", fn = entity }):finish()
    other:finish()
    assert(records.demo_factory.fn == entity)
end)

test("prefabs: bundle factories for the engine's PrefabFiles phase", function()
    local env = fixture()
    env.RegisterPrefabs = nil
    env.PrefabFiles = { "demo_existing" }
    local app = mdst.new(env):prefab_file("demo_prefab_test")
    app:add("prefabs", { prefab_name = "demo_first", banks = "leaves" })
    app:add("prefabs", { prefab_name = "demo_second", fn = entity })
    app:prepare()
    assert(#env.PrefabFiles == 1)
    app:finish()
    assert(env.PrefabFiles[2] == "demo_prefab_test")
    local first, second = mdst.export("demo_prefab_test")
    assert(first.id == "demo_first" and second.id == "demo_second")
    env.GLOBAL.TheWorld = { ismastersim = false }
    assert(first.fn().AnimState.bank == "leaves" and second.fn == entity)
end)
