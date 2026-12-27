local test, mock = require("tests.test"), require("tests.entity")
local root = os.getenv("MDST_EXAMPLE") or "examples/automation"
local catalog = require("fk_automation.catalog")

local function run(file, env)
    local path = root .. "/" .. file .. ".lua"
    if setfenv then return setfenv(assert(loadfile(path)), env)() end
    return assert(loadfile(path, "t", env))()
end

local function warehouse()
    local box = { items = {}, slots = {} }
    function box:WidgetSetup(name) self.layout = name end
    function box:Has(id, n) return (self.items[id] or 0) >= n end
    function box:IsFull() return self.full end
    function box:CanAcceptCount() return self.full and 0 or 1 end
    function box:GiveItem(item)
        if self.reject then return false end
        self.items[item.prefab] = (self.items[item.prefab] or 0) + 1
        return true
    end
    function box:ConsumeByName(id, n)
        assert(self:Has(id, n), id)
        self.items[id] = self.items[id] - n
    end
    function box:Close() self.closed = true end
    function box:DropEverything() assert(self.closed) self.dropped = self.items end
    return box
end

local function create()
    local t = mock.new()
    t.entity.AddMiniMapEntity = mock.noop
    t.MiniMapEntity = { SetIcon = mock.noop }
    t.entity.SetPristine = function()
        assert(t.fk_panel and t.fk_panel:get("mode") == 0)
        t.pristine = true
    end
    function t:AddComponent(id)
        assert(self.pristine)
        if id == "container" then self.components.container = warehouse()
        elseif id == "workable" then
            self.components.workable = {
                SetWorkAction = mock.noop, SetWorkLeft = mock.noop,
                SetOnFinishCallback = function(_, fn) t.hammer = fn end,
            }
        elseif id == "lootdropper" then self.components.lootdropper = { DropLoot = mock.noop }
        else self.components[id] = {} end
    end
    function t:DoPeriodicTask(period, fn)
        assert(period == 2)
        self.step = function(n)
            for _ = 1, n or 1 do fn() end
        end
        return { Cancel = function() self.cancelled = true end }
    end
    return t
end

local function fixture(master)
    local s = { now = 0, prefabs = {}, recipes = {}, near = {}, world = mock.new() }
    s.world.ismastersim, s.world.state = master, {}
    local G = {
        TheWorld = s.world, CreateEntity = create, MakeObstaclePhysics = mock.noop,
        STRINGS = {}, ACTIONS = {}, TECH = { SCIENCE_ONE = {}, SCIENCE_TWO = {} },
        Asset = function(kind, file) return { kind = kind, file = file } end,
        net_string = mock.netvar(""), net_byte = mock.netvar(0), net_tinybyte = mock.netvar(0),
        GetTime = function() return s.now end,
        SpawnPrefab = function(id)
            if id == s.missing then return end
            local item = mock.new()
            item.prefab, s.last = id, item
            return item
        end,
        TheSim = {
            FindEntities = function(_, _, _, _, radius, tags)
                assert(radius == (tags[1] == "pickable" and 8 or 12))
                local found = {}
                for _, t in ipairs(s.near) do
                    if t:HasTag(tags[1]) then found[#found + 1] = t end
                end
                return found
            end,
        },
    }
    local env = {
        GLOBAL = G, require = require, modname = "fk_automation", GetModConfigData = require("tests.style"),
        AddMinimapAtlas = mock.noop, AddRecipeFilter = function(f) assert(f.name == "FK_STEAM") end,
        MakePlacer = function(id) return { name = id } end,
        Prefab = function(id, fn) return { name = id, fn = fn } end,
        ActionHandler = function(action, state) return { action, state } end,
        AddStategraphActionHandler = function(_, h) assert(h[2] == "doshortaction") end,
        AddComponentAction = function(_, _, fn) s.collect = fn end,
        AddAction = function(id, _, fn)
            G.ACTIONS[id] = { id = id, fn = fn }
            return G.ACTIONS[id]
        end,
        Ingredient = function(id, n) return { id, n } end,
        AddRecipe2 = function(id, _, _, config) s.recipes[id] = config end,
    }
    env.env = env
    run("modmain", env)
    local list = { run("scripts/prefabs/fk_automation_machines", { require = require }) }
    assert(#list == 14 and #env.Assets == 10)
    for _, p in ipairs(list) do s.prefabs[p.name] = p end
    function s.spawn(key)
        local id = "fk_steam_" .. key
        assert(s.prefabs[s.recipes[id].placer] and s.recipes[id].image == id .. ".tex")
        local t = s.prefabs[id].fn()
        t.prefab, t.GUID = id, #s.near + 1
        s.near[#s.near + 1] = t
        return t
    end
    function s.shift(t, player)
        local actions = {}
        s.collect(t, player, actions, true)
        if player:HasTag("playerghost") then assert(#actions == 0) return false end
        assert(#actions == 1 and actions[1].invalid_hold_action)
        return actions[1].fn({ doer = player, target = t })
    end
    s.player = mock.new()
    s.player:AddTag("player")
    s.hub = s.spawn("boiler")
    s.box = s.hub.components.container
    return s
end

test("automation: client sees replicas and never schedules production or shifts a machine", function()
    local s = fixture(false)
    local h = s.hub
    assert(not h.fk_store and not h.step and not s.box)
    h.replica = { container = warehouse() }
    h:OnEntityReplicated()
    assert(h.replica.container.layout == "shadowchester")
    assert(not s.shift(h, s.player) and not h.fk_panel:set("pressure", 22))
    h.fk_panel.vars.pressure:set(19)
    h.fk_panel.vars.mode:set(1)
    assert(h:displaynamefn():find("19/60") and h:displaynamefn():find("木炭"))
    for _, spec in ipairs(catalog) do assert(not s.spawn(spec.key).step) end
end)

test("automation: full warehouse, failed delivery, removal and repeated fuel costs", function()
    local s = fixture(true)
    local mill, box = s.spawn("mill"), s.box
    box.items = { charcoal = 1, cutgrass = 6 }
    assert(box.layout == "shadowchester" and mill.fk_panel:get("mode") == 1)
    mill.step(3)
    assert(box.items.charcoal == 0 and box.items.cutgrass == 6)
    box.full = true
    mill.step()
    assert(mill.fk_panel:get("status") == "仓满" and mill.fk_panel:get("progress") == 6)
    box.full, box.reject = false, true
    mill.step()
    assert(s.last.removed and box.items.cutgrass == 6 and s.hub.fk_panel:get("pressure") == 12)
    box.reject, s.missing = false, "rope"
    mill.step()
    assert(mill.fk_panel:get("status") == "产物缺失")
    s.missing = nil
    mill.step(5)
    assert(box.items.rope == 2 and box.items.cutgrass == 0 and s.hub.fk_panel:get("pressure") == 10)
    s.hub:hammer()
    assert(s.hub.cancelled and box.dropped.rope == 2)
    mill.step()
    assert(mill.fk_panel:get("status") == "需附近锅炉")
end)

test("automation: every processing recipe produces once and consumes its declared inputs", function()
    local s = fixture(true)
    for _, spec in ipairs(catalog) do
        if spec.key ~= "reaper" then
            local t = s.spawn(spec.key)
            for i, mode in ipairs(spec.modes) do
                if mode.product then
                    t.fk_store.data.mode = i
                    s.hub.fk_store.data.pressure = mode.cost
                    local items = {}
                    for id, n in pairs(mode.inputs or {}) do items[id] = n end
                    s.box.items = items
                    t.step(mode.seconds / 2)
                    assert(items[mode.product] == 1 and s.hub.fk_store.data.pressure == 0)
                    for id in pairs(mode.inputs or {}) do assert(items[id] == 0) end
                end
            end
        end
    end
end)

test("automation: shared pressure, fuel overlap, rain, cave and paused boiler", function()
    local s = fixture(true)
    local wind, kiln, hub = s.spawn("wind"), s.spawn("kiln"), s.hub.fk_store.data
    hub.mode, s.box.items.log = 4, 1
    kiln.step(8)
    assert(hub.pressure == 0 and s.box.items.log == 1 and not s.box.items.charcoal)
    s.world:AddTag("cave")
    wind.step(10)
    assert(hub.pressure == 0)
    s.world.tags.cave = nil
    s.world.state.israining = true
    wind.step(10)
    assert(hub.pressure == 2)
    hub.mode = 0
    kiln.step(8)
    assert(hub.pressure == 2 and not s.box.items.charcoal)
    hub.mode = 5
    kiln.step(8)
    assert(hub.pressure == 0 and s.box.items.charcoal == 1)
    hub.pressure = 59
    wind.step(20)
    assert(hub.pressure == 60)
end)

test("automation: harvest only mature whitelisted plants, preserve actual loot and prevent a double pick", function()
    local s = fixture(true)
    local one, two = s.spawn("reaper"), s.spawn("reaper")
    local plant, picked = mock.new(), 0
    plant.prefab = "grass"
    plant:AddTag("pickable")
    local loot = mock.new()
    loot.prefab = "cutgrass"
    plant.components.pickable = {
        product = "cutgrass", CanBePicked = function() return picked == 0 end,
        Pick = function(_, picker)
            assert(picker == one)
            picked = picked + 1
            return true, { loot }
        end,
    }
    s.near[#s.near + 1] = plant
    s.box.items.charcoal = 1
    s.box.full = true
    one.step(3)
    assert(picked == 0 and s.box.items.charcoal == 1)
    s.box.full, plant.prefab = false, "unknown"
    one.step(3)
    assert(picked == 0)
    plant.prefab = "grass"
    two.step(2)
    one.step(3)
    two.step()
    assert(picked == 1 and s.box.items.cutgrass == 1 and s.hub.fk_panel:get("pressure") == 11)
end)

test("automation: server rechecks players, throttles competing shifts, saves and protects newer data", function()
    local s = fixture(true)
    local t, p = s.spawn("mill"), s.player
    p.Transform:SetPosition(5, 0, 0)
    assert(not s.shift(t, p))
    p.Transform:SetPosition(1, 0, 0)
    p:AddTag("playerghost")
    assert(not s.shift(t, p))
    p.tags.playerghost = nil
    local second = mock.new()
    second:AddTag("player")
    assert(s.shift(t, p) and not s.shift(t, second))
    s.box.items = { charcoal = 1, log = 3 }
    t.step(3)
    local record, restored = {}, s.spawn("mill")
    t:OnSave(record)
    restored:OnLoad(record)
    assert(restored.fk_panel:get("mode") == 2 and restored.fk_panel:get("progress") == 6)
    restored.step(3)
    assert(s.box.items.boards == 1)
    s.now = 1
    assert(s.shift(restored, second) and restored.fk_store.data.mode == 3)
    record.mdst_save_fk_steam_mill.version = 77
    restored:OnLoad(record)
    restored.step()
    assert(restored.fk_store.blocked and not s.shift(restored, p))
    local saved = {}
    restored:OnSave(saved)
    assert(saved.mdst_save_fk_steam_mill.version == 77)
end)

test("automation: nearest boiler wins and a blocked line never spends the neighbour's supply", function()
    local s = fixture(true)
    local other, drill = s.spawn("boiler"), s.spawn("drill")
    local b = other.components.container
    s.box.items.charcoal, b.items.charcoal = 2, 2
    function drill.GetDistanceSqToInst(_, inst) return inst == other and 4 or 9 end
    b.full = true
    b.slots[1] = { prefab = "rocks", components = { stackable = { IsFull = function() return true end } } }
    drill.step(8)
    assert(s.box.items.charcoal == 2 and b.items.charcoal == 2 and not s.last)
    b.full = false
    drill.step(8)
    assert(b.items.rocks == 1 and not s.box.items.rocks)
    other:hammer()
    drill.step(8)
    assert(s.box.items.rocks == 1 and s.box.items.charcoal == 1)
end)

test("automation: competing machines recheck stock and paused modes survive a reload", function()
    local s = fixture(true)
    local a, b = s.spawn("mill"), s.spawn("mill")
    s.box.items = { cutgrass = 3, charcoal = 1 }
    a.step(3)
    b.step(3)
    a.step()
    b.step()
    assert(s.box.items.rope == 1 and s.hub.fk_panel:get("pressure") == 11)
    assert(b.fk_panel:get("progress") == 6 and b.fk_panel:get("status") == "缺原料")
    for i = 1, 4 do
        s.now = i
        assert(s.shift(b, s.player))
    end
    local record = {}
    b:OnSave(record)
    local copy = s.spawn("mill")
    copy:OnLoad(record)
    s.box.items.cutgrass = 3
    copy.step(4)
    assert(copy.fk_panel:get("mode") == 0 and s.box.items.rope == 1)
end)
