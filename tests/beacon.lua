local test, mock = require("tests.test"), require("tests.entity")
local root = os.getenv("MDST_EXAMPLE") or "examples/beacon"
local function run(file, env)
    local path = root .. "/" .. file .. ".lua"
    if setfenv then return setfenv(assert(loadfile(path)), env)() end
    return assert(loadfile(path, "t", env))()
end

local function fixture(master)
    local ui = require("tests.widgets")()
    local s = { ui = ui, time = 0 }
    local function create()
        local inst = mock.new()
        local add = inst.AddComponent
        function inst:AddComponent(id)
            if id == "fk_beacon_ledger" then
                self.components[id] = require("components/fk_beacon_ledger")(self)
            elseif id == "workable" then
                self.components[id] = {
                    SetWorkAction = mock.noop, SetWorkLeft = mock.noop, SetOnFinishCallback = mock.noop,
                }
            else add(self, id) end
        end
        return inst
    end
    local G = {
        STRINGS = {}, ACTIONS = {}, TECH = { NONE = {} }, BODYTEXTFONT = "font",
        CreateEntity = create, MakeObstaclePhysics = mock.noop, TheWorld = { ismastersim = master },
        AllPlayers = {}, net_string = mock.netvar(""), GetTime = function() return s.time end,
        SpawnPrefab = function(id)
            local inst = mock.new()
            inst.prefab = id
            if id == "flint" then inst.components.inventoryitem = {} else assert(id == "small_puff") end
            return inst
        end,
    }
    local env = {
        GLOBAL = G, modname = "fk_beacon", require = ui.require, GetModConfigData = require("tests.style"),
        MakePlacer = function(id) return { name = id } end,
        Prefab = function(id, fn) return { name = id, fn = fn } end,
        AddClassPostConstruct = function(_, fn) s.build = fn end,
        AddPlayerPostInit = function(fn) s.attach = fn end,
        AddPrefabPostInit = function(name, fn) assert(name == "fk_beacon") s.init = fn end,
        AddReplicableComponent = function(id) assert(id == "fk_beacon_ledger") end,
        ActionHandler = function(action, state) return { action, state } end,
        AddStategraphActionHandler = function(_, h) assert(h[2] == "doshortaction") end,
        AddComponentAction = function(_, _, fn) s.collect = fn end,
        AddAction = function(id, label, fn)
            assert(label == "问询")
            G.ACTIONS[id] = { id = id, fn = fn }
            return G.ACTIONS[id]
        end,
        Ingredient = function(id, n) assert(id == "twigs" and n == 2) return {} end,
        AddRecipe2 = function(id, _, _, cfg) assert(id == "fk_beacon" and cfg.placer == "fk_beacon_placer") end,
        AddModRPCHandler = function(_, _, fn) s.rpc = fn end,
        GetModRPC = function(_, name) return name end,
        SendModRPCToServer = function(name, index, rev) s.sent = { name, index, rev } end,
    }
    env.env = env
    run("modmain", env)
    local site, placer = run("scripts/prefabs/fk_beacon_site", { require = require })
    assert(placer.name == "fk_beacon_placer")
    s.station = site.fn()
    s.init(s.station)
    function s.player()
        local p = mock.new()
        p:AddTag("player")
        if master then
            p:AddComponent("health")
            local counts = { twigs = 0, flint = 0 }
            p.components.inventory = {
                counts = counts,
                CanAcceptCount = function() return 1 end,
                GiveItem = function(_, item) counts[item.prefab] = counts[item.prefab] + 1 return true end,
                Has = function(_, id, n) return counts[id] >= n, counts[id] end,
                ConsumeByName = function(_, id, n) counts[id] = counts[id] - n end,
            }
        end
        s.attach(p)
        table.insert(G.AllPlayers, p)
        return p
    end
    function s.ask(player)
        local actions = {}
        s.collect(s.station, player, actions, true)
        return actions[1].fn({ doer = player, target = s.station })
    end
    function s.choose(p, index, rev)
        s.time = s.time + 1
        return s.rpc(p, index, rev or tonumber(p.fk_beacon_menu:get("menu"):match("^%d+")))
    end
    return s
end

test("beacon: ask, trade, reject replay, persist reputation and reject out of range", function()
    local s = fixture(true)
    local p, ledger = s.player(), s.station.components.fk_beacon_ledger
    local counts = p.components.inventory.counts
    assert(s.ask(p) and s.choose(p, 1) and p.fk_beacon_menu:get("menu"):find("需要一根树枝"))
    counts.twigs = 6
    for _ = 1, 5 do assert(s.choose(p, 1)) end
    assert(not s.choose(p, 1, 2) and counts.flint == 5 and counts.twigs == 1)
    assert(s.station:HasTag("fk_beacon_trusted") and ledger.count == 5)
    local next_site = fixture(true).station
    next_site.components.fk_beacon_ledger:OnLoad(ledger:OnSave())
    assert(next_site.components.fk_beacon_ledger.reputation:get() == 7)
    p.GetDistanceSqToInst = function() return 20 end
    assert(not s.choose(p, 1) and counts.twigs == 1 and p.fk_beacon_menu:get("menu"):find("靠近"))
end)

test("beacon: two players form a party, transfer leadership and stop on removal", function()
    local s = fixture(true)
    local a, b = s.player(), s.player()
    assert(s.ask(a) and s.ask(b) and s.choose(a, 2) and s.choose(b, 2))
    assert(s.choose(a, 1) and s.choose(a, 2) and b.fk_beacon_menu:get("team"):find("邀请"))
    assert(s.choose(b, 3) and b.fk_beacon_menu:get("team"):find("队员"))
    a:Remove()
    assert(b.fk_beacon_menu:get("team"):find("队长"))
    s.station:Remove()
    assert(not s.choose(b, 1))
end)

test("beacon: client predicts action and sends just the visible index and revision", function()
    local s = fixture(false)
    local p = s.player()
    assert(not s.ask(p) and not s.station.components.fk_beacon_ledger)
    p.fk_beacon_menu.vars.menu:set("42\n旅人\n交易\n组队\n告辞")
    s.build(s.ui.controls(p))
    s.ui.labels["组队"].click()
    assert(s.sent[1] == "choose" and s.sent[2] == 2 and s.sent[3] == 42)
end)
