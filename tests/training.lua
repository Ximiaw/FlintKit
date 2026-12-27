local test = require("tests.test")
local root = os.getenv("MDST_EXAMPLE") or "examples/training"
local function run(path, env)
    local file = root .. "/" .. path .. ".lua"
    if setfenv then return setfenv(assert(loadfile(file)), env)() end
    return assert(loadfile(file, "t", env))()
end

local function noop() end
local function entity()
    local listeners = {}
    local inst = {
        components = {}, tags = {}, Network = {}, GUID = 1,
        entity = { AddTransform = noop, AddNetwork = noop, AddAnimState = noop, SetPristine = noop },
        Transform = { GetWorldPosition = function() return 0, 0, 0 end, SetPosition = noop },
        AnimState = { SetMultColour = noop, SetBank = noop, SetBuild = noop, PlayAnimation = noop,
            SetLightOverride = noop },
        IsValid = function() return true end, GetDistanceSqToInst = function() return 16 end,
        DoTaskInTime = function() return { Cancel = noop } end,
        DoPeriodicTask = function() return { Cancel = noop } end,
    }
    function inst:HasTag(tag) return self.tags[tag] end
    function inst:AddTag(tag) self.tags[tag] = true end
    function inst.ListenForEvent(_, event, fn)
        listeners[event] = listeners[event] or {}
        table.insert(listeners[event], fn)
    end
    inst.RemoveEventCallback = noop
    function inst:PushEvent(event, data)
        for _, fn in ipairs(listeners[event] or {}) do fn(self, data) end
    end
    function inst.AddComponent(owner, name)
        local hp = { currenthealth = 150, max = 150, IsInvincible = function() return false end }
        function hp:SetMaxHealth(n) self.currenthealth, self.max = n, n end
        function hp:GetPercent() return self.currenthealth / self.max end
        function hp:IsDead() return self.currenthealth <= 0 end
        function hp:DoDelta(n)
            self.currenthealth = math.max(0, self.currenthealth + n)
            inst:PushEvent("healthdelta")
            if self:IsDead() then inst:PushEvent("death") end
        end
        owner.components[name] = hp
    end
    return inst
end

local function netvar(initial)
    return function()
        local v = initial
        return { value = function() return v end, set = function(_, nextval) v = nextval end }
    end
end

local function fixture(master)
    local state = { now = 0 }
    local G = {
        STRINGS = {}, CreateEntity = entity, GetTime = function() return state.now end,
        net_bool = netvar(false), net_byte = netvar(0), net_ushortint = netvar(0),
        TheWorld = { ismastersim = master, Map = {
            IsAboveGroundAtPoint = function() return true end, IsPassableAtPoint = function() return true end,
            GetPlatformAtPoint = noop,
        } },
        TheSim = { FindEntities = function() return { state.prism } end },
    }
    local env = {
        GLOBAL = G, modname = "fk_training", require = require,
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

test("training: remote HUD dispatches only the action, without server controllers", function()
    local s = fixture(false)
    local p = s.player
    local t = s.spawn("fk_training_prism")
    assert(not p.fk_slot and not p.fk_skills and not t.fk_boss and not t.components.health)
    assert(not p.fk_readout:set("charge", 3) and t.fk_meter:get("hp") == 0)
    local button, label = "widgets/textbutton", "widgets/text"
    local oldbutton, oldtext = package.loaded[button], package.loaded[label]
    local function widget()
        return {
            SetTextSize = noop, SetPosition = noop, SetClickable = noop, SetText = noop,
            SetString = function(_, line) s.line = line end,
            SetOnClick = function(_, fn) s.click = fn end,
            inst = { DoPeriodicTask = function(_, _, fn) s.draw = fn end },
        }
    end
    package.loaded[button], package.loaded[label] = widget, widget
    local ok, err = pcall(s.panel, { owner = p, topleft_root = { AddChild = function(_, w) return w end } })
    package.loaded[button], package.loaded[label] = oldbutton, oldtext
    assert(ok, err)
    s.draw()
    s.click()
    assert(s.line:find("0/300") and s.sent == "fk_training.train")
end)

test("foundations: selective installation and preflight never leak across applications", function()
    local install, mdst = require("mdst.foundations"), require("mdst")
    local a, b = mdst.new({}), mdst.new({})
    test.raises("unknown foundation", function() install(a, {"buff", "typo"}) end)
    test.raises("duplicate foundation", function() install(a, {"buff", "buff"}) end)
    local first, second = install(a, {"buff"}), install(b, {"buff"})
    assert(first.buff ~= second.buff and not first.skill)
    test.raises("duplicate module", function() install(a, {"skill", "buff"}) end)
    test.raises("unknown module", function() a:module("skill") end)
end)
