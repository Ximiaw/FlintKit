local test = require("tests.test")
local mdst = require("mdst")
local Equipment = require("mdst.equipment")

local function entity()
    local inv = {}
    function inv:GetEquippedItem(slot) return self[slot] end
    local inst = { components = { inventory = inv }, events = {} }
    function inst:IsValid() return not self.invalid end
    function inst:ListenForEvent(name, fn)
        assert(not self.events[name])
        self.events[name] = fn
    end
    function inst:RemoveEventCallback(name, fn)
        assert(self.events[name] == fn)
        self.events[name] = nil
    end
    return inst
end

local function config()
    return {
        id="kit", gems={ amber={speed=2}, fire={power=5} }, affixes={ sharp={power=1}, tall={speed=1} },
        sets={ hunt={ [1]={speed=1}, [2]={power=4} } },
        items={
            bow={ slot="main", set="hunt", stats={power=3}, max_level=2, growth={power=2},
                sockets=2, affixes={"sharp","tall"} },
            axe={ slot="main", stats={power=5} },
            coat={ slot="coat", set="hunt", stats={resist=.1} },
        },
        on_change=function(inst, gear, reason)
            inst.reason = reason
            inst.stats = gear:stats()
        end,
    }
end

local function fixture(c)
    local adapter, world = Equipment.adapter(), { ismastersim=true }
    local app = mdst.new({ TheWorld=world }):use("equipment", adapter, 27)
    app:add("equipment", c or config()):finish()
    local inst = entity()
    return adapter:attach(inst, "kit"), inst, adapter, world
end

test("equipment preflight rejects inconsistent slots, missing modifiers and duplicate names atomically", function()
    for _, items in ipairs({
        {}, { bad={slot="a", set="missing"} }, { bad={slot="a", affixes={"unknown"}} },
        { bad={slot="a", sockets=.5} }, { bad={slot="a", stats={hp=0/0}} },
        { a={slot="hands", prefab="axe"}, b={slot="hands"} },
        { a={slot="hands", prefab="axe"}, b={slot="hands", prefab="axe"} },
        { a={slot="main", max_level=-1} },
    }) do
        local adapter = Equipment.adapter()
        local app = mdst.new({}):use("equipment", adapter, 27)
        app:add("equipment", config()):add("equipment", {id="bad",items=items})
        test.raises("prepare equipment[2]", function() app:finish() end)
        test.raises("unknown equipment", function() adapter:attach(entity(), "kit") end)
    end
    local app = mdst.new({}):use("equipment", Equipment.adapter(), 27)
    app:add("equipment", config()):add("equipment", config())
    test.raises("duplicate equipment", function() app:finish() end)
end)

test("equipment preserves independent item profiles and accumulates all eligible set tiers", function()
    local c = config()
    local gear, p = fixture(c)
    c.items.bow.stats.power, c.affixes.sharp.power = 300, 100
    assert(not gear:equip("bad") and not gear:upgrade("main"))
    assert(gear:equip("bow") and not gear:equip("bow") and p.stats.power == 4 and p.stats.speed == 1)
    assert(gear:equip("coat") and gear:upgrade("main") and gear:socket("main", "amber"))
    local stats, sets = gear:stats()
    assert(stats.power == 10 and stats.resist == .1 and stats.speed == 3 and sets.hunt == 2)
    assert(gear:equip("axe") and p.stats.power == 5 and p.stats.speed == 1)
    assert(gear:equip("bow") and p.stats.power == 10 and p.stats.speed == 3)
    assert(gear:unequip("coat") and p.stats.power == 6 and p.reason == "unequip")
    assert(gear:unequip("main") and not next(p.stats))
end)

test("equipment charges once for allowed changes, handles refusal and protects against reentrant payment", function()
    local c, calls, gear = config(), 0, nil
    c.pay = function(_, action, id, value)
        calls = calls + 1
        assert(id == "bow" and not gear:upgrade("main"))
        if calls == 1 then return false, "broke" end
        if calls == 2 then error("bad shop") end
        if action == "upgrade" then assert(value == calls - 2) end
        return true
    end
    gear = fixture(c)
    assert(not gear:upgrade("main") and gear:equip("bow"))
    local ok, why = gear:upgrade("main")
    assert(not ok and why == "broke" and gear:inspect("bow").level == 0)
    test.raises("bad shop", function() gear:upgrade("main") end)
    assert(gear:upgrade("main") and gear:upgrade("main") and not gear:upgrade("main"))
    assert(not gear:reforge("main", "sharp") and not gear:reforge("main", "unknown"))
    assert(not gear:socket("main", "missing") and calls == 4)
    assert(gear:reforge("main", "tall") and gear:socket("main", "amber") and gear:socket("main", "fire"))
    assert(not gear:socket("main", "fire") and gear:stats().power == 12 and gear:stats().speed == 4)
    local removed, gem = gear:unsocket("main", 1)
    assert(removed and gem == "amber" and not gear:unsocket("main", 2) and calls == 8)
    assert(gear:inspect("bow").gems[1] == "fire")
end)

test("equipment snapshots are independent and rejected loads do not change properties", function()
    local gear, _, adapter = fixture()
    assert(gear:equip("bow") and gear:upgrade("main") and gear:socket("main", "fire"))
    local data = gear:save()
    local other = adapter:attach(entity(), "kit")
    assert(other:load(data) and other:stats().power == 11)
    data.records.bow.gems[1] = "unknown"
    test.raises("invalid gem", function() other:load(data) end)
    assert(other:inspect("bow").gems[1] == "fire" and gear:inspect("bow").gems[1] == "fire")
    data = gear:save()
    data.slots.main = "coat"
    test.raises("invalid slot", function() other:load(data) end)
    data = gear:save()
    data.records.bow.level = 3
    test.raises("level", function() other:load(data) end)
    assert(other:stats().power == 11)
end)

test("equipment reads live DST slots, ignores event payloads and never restores a stale inventory", function()
    local c = config()
    c.items.bow.prefab, c.items.axe.prefab = "spear", "axe"
    local _, _, adapter = fixture(c)
    local p = entity()
    local inv = p.components.inventory
    inv.main = {prefab="spear"}
    local gear = adapter:attach(p, "kit")
    assert(gear:equipped("main") == "bow" and not gear:unequip("main") and not gear:equip("axe"))
    assert(gear:upgrade("main") and gear:stats().power == 6)
    local saved = gear:save()
    assert(saved.slots.main == nil)
    inv.main = {prefab="unknown"}
    p.events.equip(p, {item={prefab="spear"}})
    assert(not gear:equipped("main") and not next(p.stats))
    inv.main = {prefab="axe"}
    assert(gear:load(saved) and gear:equipped("main") == "axe")
    inv.main = nil
    p.events.unequip()
    assert(not next(p.stats))
    p.events.onremove()
    assert(not next(p.events) and not gear:equip("coat"))
    local missing = entity()
    missing.components.inventory = nil
    assert(not adapter:attach(missing, "kit") and not next(missing.events))
end)

test("equipment controller isolates clients, invalid targets and repeated attachment", function()
    local gear, p, adapter, world = fixture()
    assert(adapter:attach(p, "kit") == gear and gear:equip("coat"))
    world.ismastersim = false
    local other = entity()
    local client, why = adapter:attach(other, "kit")
    assert(not client and why == "client" and not next(other.events))
    assert(not gear:unequip("coat") and not gear:load(gear:save()))
    world.ismastersim = true
    other.invalid = true
    assert(not adapter:attach(other, "kit"))
    gear:detach()
    gear:detach()
    assert(p.reason == "detach" and not next(p.stats) and not next(p.events))
end)
