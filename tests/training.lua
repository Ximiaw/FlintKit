local kit = require("tests.kit")
local test = require("tests.test")
local root = os.getenv("MDST_EXAMPLE") or "examples/training"
local function run(path, env)
    local file = root .. "/" .. path .. ".lua"
    if setfenv then return setfenv(assert(loadfile(file)), env)() end
    return assert(loadfile(file, "t", env))()
end

local mock = require("tests.entity")
local noop, entity, netvar = mock.noop, mock.new, mock.netvar

local function fixture(master)
    local state = { now = 0, ui = require("tests.widgets")() }
    local G = {
        STRINGS = {}, BODYTEXTFONT = "font", CreateEntity = entity, GetTime = function() return state.now end,
        net_bool = netvar(false), net_byte = netvar(0), net_ushortint = netvar(0),
        TheWorld = { ismastersim = master, Map = {
            IsAboveGroundAtPoint = function() return true end, IsPassableAtPoint = function() return true end,
            GetPlatformAtPoint = noop,
        } },
        TheSim = { FindEntities = function() return { state.prism } end },
    }
    local env = {
        GetModConfigData = require("tests.style"),
        GLOBAL = G, modname = "fk_training", require = state.ui.require,
        Prefab = function(id, fn) return { name = id, fn = fn } end,
        AddPlayerPostInit = function(fn) state.attach = fn end,
        AddClassPostConstruct = function(_, fn) state.panel = fn end,
        AddModRPCHandler = function(ns, name, fn)
            assert(name == "train" and ns == "fk_training")
            state.rpc = fn
        end,
        GetModRPC = function(ns, name) return ns .. "." .. name end,
        SendModRPCToServer = function(id) state.sent = id end,
    }
    env.env = env
    local info = {}
    run("modinfo", info)
    assert(info.dst_compatible and info.all_clients_require_mod)
    run("modmain", env)
    assert(env.PrefabFiles[1] == "fk_training")
    local prefab = run("scripts/prefabs/fk_training", {require = require})
    G.SpawnPrefab = function(name)
        assert(name == prefab.name)
        state.prism = prefab.fn()
        state.prism.prefab = name
        return state.prism
    end
    state.spawn = G.SpawnPrefab
    local p = entity()
    p:AddTag("player")
    p:AddComponent("health")
    p.components.hunger = {current = 30, DoDelta = function(self, n) self.current = self.current + n end}
    state.attach(p)
    state.player = p
    return state
end

test("training: host validates RPC, spends resources, stacks, persists, phases and wins", function()
    local s = fixture(true)
    local p = s.player
    s.rpc(p, "untrusted")
    assert(not s.prism)
    p.tags.playerghost = true
    s.rpc(p)
    assert(not s.prism)
    p.tags.playerghost = nil
    s.rpc(p)
    local t = s.prism
    assert(t.fk_meter:get("shield") == 40 and t.fk_meter:get("hp") == 300)
    s.now = 1
    s.rpc(p)
    assert(p.fk_readout:get("charge") == 1 and t.fk_meter:get("shield") < 40)
    s.now = 1.5
    s.rpc(p)
    assert(p.components.hunger.current == 29)
    local messages = {}
    p.components.talker = { Say = function(_, line) messages[#messages + 1] = line end }
    s.now = 1.8
    s.rpc(p)
    assert(messages[1] == "共鸣还在冷却。")
    local d = {}
    p:OnSave(d)
    p.fk_buffs:dispel("buff")
    p.fk_skills:reset("resonate")
    p:OnLoad(d)
    assert(p.fk_readout:get("charge") == 1 and math.abs(p.fk_skills:remaining("resonate") - .7) < .001)
    s.now = 3
    p.components.hunger.current = 0
    s.rpc(p)
    assert(messages[2] == "需要至少 1 点饥饿值。" and p.fk_readout:get("charge") == 1)
    p.components.hunger.current = 29
    p.fk_skills:set_enabled("resonate", false)
    s.now = 4
    s.rpc(p)
    assert(messages[3] == "共鸣已停用。" and p.components.hunger.current == 29)
    p.fk_skills:set_enabled("resonate", true)
    for _ = 1, 12 do
        s.now = s.now + 2
        s.rpc(p)
        if t.fk_boss.won then break end
    end
    assert(t.fk_boss.won and t.fk_meter:get("phase") == 2)
    assert(p.fk_readout:get("wins") == 1)
end)

test("training: corrupt skills preserve player state and network values until a valid migration", function()
    local s = fixture(true)
    local p = s.player
    assert(p.fk_buffs:apply("charge"))
    local charge, changes = p.fk_readout.vars.charge, {}
    local set = charge.set
    charge.set = function(v, n)
        changes[#changes + 1] = n
        set(v, n)
    end
    local bad = p.fk_slot:save()
    bad.data.buffs.charge.stacks, bad.data.wins = 3, 9
    bad.data.skills.resonate = { remaining = -5 }
    assert(not p.fk_slot:load(bad) and p.fk_slot:save() == bad)
    assert(p.fk_buffs:stacks("charge") == 1 and p.fk_readout:get("charge") == 1 and p.fk_readout:get("wins") == 0)
    s.rpc(p)
    assert(not s.prism)
    local old = { version = 1, data = { buffs = { charge = { stacks = 2 } }, skills = {} } }
    assert(p.fk_slot:load(old) and not p.fk_slot.blocked and not old.data.wins)
    assert(#changes == 1 and changes[1] == 2)
    assert(p.fk_readout:get("charge") == 2 and p.fk_readout:get("wins") == 0)
    local invalid = p.fk_slot:save()
    invalid.data.wins, invalid.data.buffs = 65536, {}
    assert(not p.fk_slot:load(invalid) and p.fk_buffs:stacks("charge") == 2)
    invalid.data.wins = 6
    assert(p.fk_slot:load(invalid) and p.fk_readout:get("charge") == 0 and p.fk_readout:get("wins") == 6)
end)

test("training: prism rejects damaged boss or oversized shield without changing combat or display", function()
    local s = fixture(true)
    local t = s.spawn("fk_training_prism")
    local bad, good = t.fk_slot:save(), t.fk_slot:save()
    bad.data.defense.shield, bad.data.boss.phase = 3, 10
    assert(not t.fk_slot:load(bad) and t.fk_slot:save() == bad)
    assert(t.fk_meter:get("shield") == 40 and t.fk_defense:shield() == 40 and t.fk_boss.phase == 1)
    s.rpc(s.player)
    assert(s.player.components.hunger.current == 30)
    bad.data.defense.shield, bad.data.boss.phase = 256, 2
    assert(not t.fk_slot:load(bad) and t.fk_boss.phase == 1)
    good.data.defense.shield, good.data.boss.phase = 3, 2
    assert(t.fk_slot:load(good) and t.fk_meter:get("shield") == 3 and t.fk_meter:get("phase") == 2)
end)

test("training: remote HUD dispatches only the action, without server controllers", function()
    local s = fixture(false)
    local p = s.player
    local t = s.spawn("fk_training_prism")
    assert(not p.fk_slot and not p.fk_skills and not t.fk_boss and not t.components.health)
    assert(not p.fk_readout:set("charge", 3) and t.fk_meter:get("hp") == 0)
    s.panel(s.ui.controls(p))
    s.ui.labels["共鸣训练场"].click()
    s.ui.labels["召唤 / 共鸣"].click()
    local found = false
    for _, widget in ipairs(s.ui.widgets) do
        if widget.text and widget.text:find("0/300") then found = true end
    end
    assert(found and s.sent == "fk_training.train")
end)

test("foundations: selective installation and preflight never leak across applications", function()
    local install, mdst = kit("foundations"), kit()
    local a, b = mdst.new({}), mdst.new({})
    test.raises("unknown foundation", function() install(a, {"buff", "typo"}) end)
    test.raises("duplicate foundation", function() install(a, {"buff", "buff"}) end)
    local first, second = install(a, {"buff"}), install(b, {"buff"})
    assert(first.buff ~= second.buff and not first.skill)
    test.raises("duplicate module", function() install(a, {"skill", "buff"}) end)
    test.raises("unknown module", function() a:module("skill") end)
end)
