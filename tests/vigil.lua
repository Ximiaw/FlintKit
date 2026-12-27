local test, mock = require("tests.test"), require("tests.entity")
local root = os.getenv("MDST_EXAMPLE") or "examples/vigil"
local noop = mock.noop

local function load_entry(file, env)
    env.env = env
    local path = root .. "/" .. file .. ".lua"
    if setfenv then return setfenv(assert(loadfile(path)), env)() end
    return assert(loadfile(path, "t", env))()
end

local function config(key)
    if key == "intensity" then return 1 end
    return require("tests.style")(key)
end

local function entity()
    local inst = mock.new()
    local function stub() return setmetatable({}, { __index = function() return noop end }) end
    inst.entity.AddMiniMapEntity, inst.entity.AddLight, inst.entity.AddDynamicShadow = noop, noop, noop
    inst.Light, inst.MiniMapEntity, inst.DynamicShadow = stub(), stub(), stub()
    inst.AnimState.SetOrientation, inst.AnimState.SetLayer, inst.AnimState.SetSortOrder = noop, noop, noop
    inst.Physics.SetCollisionMask = noop
    inst.Physics.SetMotorVel = function(_, speed) inst.speed = speed end
    inst.Physics.Stop = function() inst.speed = 0 end
    inst.Hide = function() inst.hidden = true end
    inst.AnimState.PlayAnimation = function(_, name) inst.clip = name end
    local add = inst.AddComponent
    function inst:AddComponent(id)
        if id == "fkv_lamp" then
            self.components[id] = require("components/fkv_lamp")(self)
        elseif id == "health" then
            add(self, id)
            local hp = self.components.health
            function hp.SetMaxHealth(h, n) h.maxhealth, h.max, h.currenthealth = n, n, n end
        elseif id == "stackable" then
            self.components[id] = { StackSize = function() return 1 end }
        else
            self.components[id] = stub()
        end
    end
    function inst:GetDistanceSqToInst(other)
        local x, _, z = self.Transform:GetWorldPosition()
        local u, _, v = other.Transform:GetWorldPosition()
        return (x-u)^2 + (z-v)^2
    end
    return inst
end

local function fixture(master)
    local ui = require("tests.widgets")()
    local s = { time = 0, defs = {}, rpc = {}, recipes = {}, dishes = {}, ui = ui, late = {} }
    local G = {
        STRINGS = {}, ACTIONS = {}, TECH = { NONE = {} }, EQUIPSLOTS = { HANDS = "hands" },
        TUNING = { STACK_SIZE_SMALLITEM = 40 }, FOODTYPE = { MEAT = 1, VEGGIE = 2 },
        COLLISION = { GROUND = 1 },
        ANIM_ORIENTATION = { OnGround = 2 }, BODYTEXTFONT = "font", Asset = function() return {} end,
        AllPlayers = {}, TheWorld = { ismastersim = master, Map = {
            IsPassableAtPoint = function() return not s.blocked end,
            IsOceanAtPoint = noop, IsGroundTargetBlocked = noop,
        } },
        CreateEntity = entity, MakeInventoryPhysics = noop, MakeFlyingCharacterPhysics = noop,
        MakeObstaclePhysics = noop,
        GetTime = function() return s.time end, net_string = mock.netvar(""), net_uint = mock.netvar(0),
        net_ushortint = mock.netvar(0), net_bool = mock.netvar(false),
    }
    function G.SpawnPrefab(id)
        if id == "small_puff" then return entity() end
        local inst = assert(s.defs[id], id).fn()
        inst.prefab = id
        if id == "fkv_tower" then s.init(inst) end
        return inst
    end
    local env = {
        GLOBAL = G, modname = "fk_vigil", require = ui.require, GetModConfigData = config,
        AddRecipeFilter = noop, AddMinimapAtlas = noop, RegisterInventoryItemAtlas = noop,
        AddIngredientValues = noop, AddCookerRecipe = function(_, d) s.dishes[d.name] = d end,
        AddRecipe2 = function(name, _, _, cfg) s.recipes[name] = cfg end,
        Ingredient = function(id, n) return { type = id, amount = n } end,
        Prefab = function(id, fn) return { name = id, fn = fn } end,
        MakePlacer = function(id) return { name = id } end,
        AddPlayerPostInit = function(fn) s.attach = fn end,
        AddPrefabPostInit = function(id, fn) assert(id == "fkv_tower") s.init = fn end,
        AddClassPostConstruct = function(_, fn) s.build = fn end,
        AddComponentAction = function(_, _, fn) s.collect = fn end,
        AddAction = function(id, _, fn)
            G.ACTIONS[id] = { id = id, fn = fn }
            return G.ACTIONS[id]
        end,
        ActionHandler = function(action, state) return { action, state } end,
        AddStategraphActionHandler = function(_, h) assert(h[2] == "doshortaction") end,
        AddModRPCHandler = function(_, id, fn) s.rpc[id] = fn end,
        GetModRPC = function(_, name) return name end,
        SendModRPCToServer = function(...) s.sent = { ... } end,
    }
    load_entry("modmain", env)
    for _, def in ipairs({ load_entry("scripts/prefabs/fk_vigil", { require = require }) }) do
        s.defs[def.name] = def
    end
    s.G, s.tower = G, G.SpawnPrefab("fkv_tower")
    function s.player()
        local p = entity()
        p:AddTag("player")
        if master then
            p:AddComponent("health")
            p.components.sanity = { DoDelta = noop }
            p.components.hunger = { current = 100, DoDelta = function(h, n) h.current = h.current + n end }
            local bag = { fkv_pollen = 5 }
            p.bag = bag
            p.components.inventory = {
                Has = function(_, id, n) return (bag[id] or 0) >= n, bag[id] or 0 end,
                ConsumeByName = function(_, id, n) bag[id] = bag[id] - n end,
                GiveItem = function(_, item) bag[item.prefab] = (bag[item.prefab] or 0) + 1 return true end,
                CanAcceptCount = function() return 1 end, GetNextAvailableSlot = noop,
            }
        end
        p.DoTaskInTime = function(_, delay, fn)
            if delay == 0 then table.insert(s.late, fn) end
            return { Cancel = noop }
        end
        s.attach(p)
        table.insert(G.AllPlayers, p)
        return p
    end
    function s.flush()
        local calls = s.late
        s.late = {}
        for _, fn in ipairs(calls) do fn() end
    end
    function s.open(p)
        local actions = {}
        s.collect(s.tower, p, actions, true)
        return actions[1].fn({ doer = p, target = s.tower })
    end
    function s.choose(p, i, rev)
        s.time = s.time + .25
        return s.rpc.choose(p, i, rev or tonumber(p.fkv_net:get("menu"):match("^%d+")))
    end
    function s.act(p, key, token)
        s.time = s.time + .25
        return s.rpc.act(p, key, token or p.fkv.token)
    end
    function s.begin(p)
        assert(s.open(p) and s.choose(p, 1) and s.choose(p, 3))
        return s.choose(p, 1)
    end
    return s
end

test("vigil: native forest room and dual registration", function()
    local n = 0
    load_entry("modworldgenmain", {
        require = require, GetModConfigData = config, WORLD_TILES = { FOREST = 8 },
        AddRoom = function(id, d) assert(id == "fkv_hollow" and d.contents.countprefabs.fkv_flower == 7) end,
        AddTaskPreInit = function(_, fn)
            local data = { room_choices = {} }
            fn(data)
            fn(data)
            assert(data.room_choices.fkv_hollow == 1)
            n = n + 1
        end,
    })
    assert(n == 2)
end)

test("vigil: client gets HUD, placement and recipes without server controllers", function()
    local s = fixture(false)
    local p = s.player()
    assert(not p.fkv and not s.tower.components.fkv_lamp and not s.open(p))
    assert(s.defs[s.recipes.fkv_flower.placer] and s.defs[s.recipes.fkv_tower.placer])
    assert(s.dishes.fkv_pie.test(nil, { fkv_pollen = 2 }, { fruit = 1 }))
    assert(not s.dishes.fkv_pie.test(nil, { fkv_pollen = 1 }, { fruit = 1 }))
    assert(s.dishes.fkv_soup.test(nil, { fkv_pollen = 1 }, { meat = 1, veggie = 1 }))
    assert(not s.dishes.fkv_soup.test(nil, {}, { meat = 1, veggie = 1 }))
    local controls = s.ui.controls(p)
    s.build(controls)
    local panel = controls._flint_ui_groups.flintkit[1]
    assert(not panel.open and not p.fkv_net:set("token", 2))
    p.fkv_net.vars.menu:set("10\n点灯\n添粉")
    panel:refresh()
    assert(panel.open and panel:choose(1))
    assert(s.sent[1] == "choose" and s.sent[2] == 1 and s.sent[3] == 10)
    panel:set_open(false)
    panel:refresh()
    assert(not panel.open)
    p.fkv_net.vars.active:set(true)
    p.fkv_net.vars.token:set(6)
    panel:refresh()
    s.flush()
    assert(panel.current.id == "battle" and panel:press("spark"))
    assert(s.sent[2] == "spark" and s.sent[3] == 6)
    panel:destroy()
    assert(not controls._flint_ui_groups)
end)

test("vigil: fuel and dialogue are bound to player, target, range and revision", function()
    local s = fixture(true)
    local p, q = s.player(), s.player()
    local lamp = s.tower.components.fkv_lamp
    assert(s.open(p) and s.open(q))
    assert(not s.choose(q, 1, 1) and not s.choose(p, 0) and not s.choose(p, 1.5))
    p.bag.fkv_pollen = 0
    assert(not s.choose(p, 1) and not s.tower.fk_regime)
    p.bag.fkv_pollen = 5
    assert(s.choose(p, 1) and not s.choose(p, 1, 1) and p.bag.fkv_pollen == 4)
    assert(s.choose(p, 2) and s.tower.fk_regime == "warm")
    lamp:Tick()
    local other = fixture(true).tower
    other.components.fkv_lamp:OnLoad(lamp:OnSave())
    other.components.fkv_lamp:OnPostInit()
    assert(other.fk_regime_state.left == 239 and other.fk_regime == "warm")
    q.Transform:SetPosition(10, 0, 0)
    assert(not s.choose(q, 1) and q.bag.fkv_pollen == 5)
    for _ = 1, 3 do assert(s.choose(p, 1)) end
    assert(not s.choose(p, 1) and p.bag.fkv_pollen == 1)
end)

test("vigil: quest, trade and permanent upgrades reject replays and survive loading", function()
    local s = fixture(true)
    local p = s.player()
    assert(not s.act(p, "buy") and not s.act(p, "invalid") and not s.act(p, "warden"))
    assert(s.open(p) and s.choose(p, 1))
    assert(s.act(p, "claim") and not s.act(p, "claim") and p.fkv.shop:balance() == 8)
    local token = p.fkv.token
    assert(s.act(p, "buy") and not s.act(p, "buy", token))
    assert(s.act(p, "sun") and not s.act(p, "improve"))
    assert(s.act(p, "herbalist") and not s.act(p, "warden"))
    local q, saved = s.player(), p.fkv.slot:save()
    assert(q.fkv.slot:load(saved) and q.fkv.shop:balance() == 2)
    assert(q.fkv.power:get() == 41 and q.fkv.job:has_skill("balm"))
    saved.version = 42
    assert(not q.fkv.slot:load(saved) and not s.act(q, "create") and q.fkv.slot:save().version == 42)
end)

local function duo(s)
    local p, q = s.player(), s.player()
    assert(s.act(p, "create") and s.act(p, "invite") and s.act(q, "accept") and s.act(q, "ready"))
    assert(s.begin(p) and q.fkv.run == p.fkv.run)
    return p, q, p.fkv.run
end

test("vigil: party clears three rooms, stale ticket rejected, only participants paid", function()
    local s = fixture(true)
    local p, q, run = duo(s)
    local other = s.player()
    assert(not s.act(other, "spark") and not s.act(q, "leave") and not run:trigger("clear"))
    local old = run.ticket
    assert(s.act(p, "spark") and not s.act(p, "spark"))
    for _, mob in ipairs(run.runtime.mobs) do mob.components.health:DoDelta(-500) end
    s.flush()
    assert(run.index == 2 and not run:trigger("clear", nil, old))
    for i = 1, 3 do
        q.Transform:SetPosition(run.runtime.wicks[i].Transform:GetWorldPosition())
        run.config.rooms[2].tick(p, run)
    end
    s.flush()
    assert(run.index == 3)
    local boss = run.runtime.mobs[1]
    boss.components.health:DoDelta(-600)
    assert(run.runtime.boss.phase == 2)
    boss.components.health:DoDelta(-600)
    s.flush()
    assert(not run:trigger("clear") and run.state == "won")
    assert(p.bag.fkv_silk == 2 and q.bag.fkv_heart == 1 and not other.bag.fkv_silk)
    assert(not q.fkv.run and p.fkv.wins == 1 and s.act(q, "claim") and not s.act(q, "claim"))
end)

test("vigil: removal and blocked spawning release the tower, dead players cannot cast", function()
    local s = fixture(true)
    local p, q, run = duo(s)
    local mob = run.runtime.mobs[1]
    p:Remove()
    assert(not s.tower.fkv_run and not q.fkv.run and not mob:IsValid())
    s.blocked = true
    assert(not s.begin(q) and not q.fkv.run and not s.tower.fkv_run)
    s.blocked = false
    assert(s.begin(q))
    q.components.health:DoDelta(-500)
    assert(not q.fkv.run and not s.act(q, "spark") and not s.tower.fkv_run)
end)

test("vigil: eclipse unlock, extra wicks, double drops and reward cap", function()
    local s = fixture(true)
    local p = s.player()
    assert(s.open(p) and s.choose(p, 1) and s.choose(p, 3))
    assert(not p.fkv_net:get("menu"):find("月蚀"))
    assert(s.choose(p, 2))
    assert(p.fkv.rewards:load({ last = 1, pending = {} }))
    p.fkv.wins = 1
    assert(s.choose(p, 3) and p.fkv_net:get("menu"):find("月蚀") and s.choose(p, 2))
    local trial = p.fkv.run
    assert(trial.eclipse and trial.runtime.left == 3 and s.tower.fk_regime_state.left == 60)
    for _, i in ipairs(trial.runtime.mobs) do i.components.health:DoDelta(-150) end
    s.flush()
    assert(trial.runtime.left == 5)
    for i = 1, 5 do
        p.Transform:SetPosition(trial.runtime.wicks[i].Transform:GetWorldPosition())
        trial.config.rooms[2].tick(p, trial)
    end
    s.flush()
    local hp = trial.runtime.mobs[1].components.health
    assert(hp.currenthealth == 1080)
    local boss = trial.runtime.mobs[1]
    boss.Physics:Teleport(-55, 0, 43)
    trial.config.rooms[3].tick(p, trial)
    assert(s.tower:GetDistanceSqToInst(boss) < 25)
    hp:DoDelta(-1080)
    s.flush()
    assert(trial.state == "won" and p.bag.fkv_silk == 4 and p.bag.fkv_heart == 2)
end)

test("vigil: pending invitation is not consent, a dismantled tower cancels all timers", function()
    local s = fixture(true)
    local p, q = s.player(), s.player()
    assert(s.act(p, "create") and s.act(p, "invite") and s.act(q, "accept") and s.begin(p))
    assert(not q.fkv.run and not s.act(q, "spark"))
    local mob = p.fkv.run.runtime.mobs[1]
    s.tower:Remove()
    assert(not p.fkv.run and not mob:IsValid() and p.fkv.wins == 0)
end)

test("vigil: spawn rejection or exception releases both participants and tower before retry", function()
    for _, throws in ipairs({ false, true }) do
        local s = fixture(true)
        local p, q = s.player(), s.player()
        assert(s.act(p, "create") and s.act(p, "invite") and s.act(q, "accept") and s.act(q, "ready"))
        local spawn, first = s.G.SpawnPrefab
        function s.G.SpawnPrefab(id, ...)
            if id ~= "fkv_grub" then return spawn(id, ...) end
            if first then
                if throws then error("spawn interrupted") end
                return nil
            end
            first = spawn(id, ...)
            return first
        end
        if throws then
            test.raises("spawn interrupted", function() s.begin(p) end)
        else
            assert(not s.begin(p))
        end
        assert(not first:IsValid() and not p.fkv.run and not q.fkv.run and not s.tower.fkv_run)
        assert(not s.act(p, "stop") and s.act(q, "ready"))
        s.G.SpawnPrefab = spawn
        assert(s.begin(p) and q.fkv.run == p.fkv.run and s.act(p, "stop") and not q.fkv.run)
    end
end)

local function win(s, p, q, run)
    for _, mob in ipairs(run.runtime.mobs) do mob.components.health:DoDelta(-500) end
    s.flush()
    for i = 1, 3 do
        q.Transform:SetPosition(run.runtime.wicks[i].Transform:GetWorldPosition())
        run.config.rooms[2].tick(p, run)
    end
    s.flush()
    run.runtime.mobs[1].components.health:DoDelta(-1500)
    s.flush()
    assert(run.state == "won" and run.wins == 1)
end

test("vigil: partial payout survives reload, an old participant cannot attack the next solo wave", function()
    local s = fixture(true)
    local p, q, run = duo(s)
    local give, old = q.components.inventory.GiveItem, run.session
    function q.components.inventory:GiveItem(item)
        if item.prefab == "fkv_silk" then error("payout interrupted") end
        return give(self, item)
    end
    win(s, p, q, run)
    assert(not q.fkv.run and not p.fkv.run and not s.tower.fkv_run and not run.roster)
    assert(p.bag.fkv_heart == 1 and p.bag.fkv_silk == 2 and p.fkv.rewards:status(1) == "paid")
    assert(q.bag.fkv_heart == 1 and not q.bag.fkv_silk and q.fkv.rewards:pending_count() == 2)
    assert(q.fkv.wins == 1 and q.fkv.rewards:status(1) == "pending" and q.fkv_net:get("hint"):find("补领"))
    local saved = q.fkv.slot:save()
    assert(s.begin(p) and #run.roster == 1 and not s.act(q, "spark"))
    q.fkv.run, q.fkv.session = run, old
    assert(not s.act(q, "spark") and not s.act(q, "soothe"))
    assert(s.act(q, "stop") and p.fkv.run == run)
    local copy = s.player()
    assert(copy.fkv.slot:load(saved) and copy.fkv.wins == 1 and s.act(copy, "claim"))
    assert(copy.bag.fkv_silk == 2 and not copy.bag.fkv_heart and not s.act(copy, "claim"))
    assert(copy.fkv.rewards:status(1) == "paid" and p.bag.fkv_silk == 2)
end)

test("vigil: corrupt final controller leaves currency, power and reward state intact, version one migrates", function()
    local s = fixture(true)
    local p, q = s.player(), s.player()
    assert(s.open(p) and s.choose(p, 1) and s.act(p, "claim"))
    local record = p.fkv.slot:save()
    record.data.gather = {}
    assert(not q.fkv.slot:load(record) and q.fkv.slot.blocked)
    assert(q.fkv.shop:balance() == 0 and q.fkv.power:get() == 34 and q.fkv.kindle:state() == "active")
    assert(q.fkv.slot:save() == record and not s.act(q, "create"))
    local legacy = p.fkv.slot:save()
    legacy.version, legacy.data.wins, legacy.data.rewards = 1, 3, nil
    assert(q.fkv.slot:load(legacy) and q.fkv.wins == 3 and q.fkv.shop:balance() == 8)
    assert(q.fkv.rewards:status(3) == "paid" and not s.act(q, "claim") and not q.bag.fkv_heart)
end)

test("vigil: leader with a full inventory never blocks the other player or grants duplicate loot", function()
    local s = fixture(true)
    local p, q, run = duo(s)
    local bag = p.components.inventory
    local can_accept = bag.CanAcceptCount
    bag.CanAcceptCount = function() return 0 end
    win(s, p, q, run)
    assert(not p.fkv.run and not q.fkv.run and not s.tower.fkv_run)
    assert(not p.bag.fkv_heart and p.fkv.rewards:pending_count() == 3)
    assert(q.bag.fkv_heart == 1 and q.bag.fkv_silk == 2 and q.fkv.rewards:status(1) == "paid")
    assert(s.act(p, "claim") and p.fkv.rewards:pending_count() == 3)
    bag.CanAcceptCount = can_accept
    assert(s.act(p, "claim") and not s.act(p, "claim") and p.fkv.wins == 1)
    assert(p.bag.fkv_heart == 1 and p.bag.fkv_silk == 2 and p.fkv.rewards:pending_count() == 0)
    local saved, other = p.fkv.slot:save(), s.player()
    saved.data.wins = 0
    assert(not other.fkv.slot:load(saved) and other.fkv.slot.blocked and other.fkv.wins == 0)
end)

test("vigil: interrupted victory event releases both participants and keeps the leader's reward", function()
    local s = fixture(true)
    local p, q, run = duo(s)
    p:ListenForEvent("fkv_won", function() error("notification error") end)
    test.raises("notification error", function() win(s, p, q, run) end)
    assert(not p.fkv.run and not q.fkv.run and not s.tower.fkv_run and run.state == "won")
    assert(q.bag.fkv_heart == 1 and q.fkv.wins == 1 and p.fkv.rewards:pending_count() == 3)
    assert(s.act(p, "claim") and p.bag.fkv_heart == 1 and p.bag.fkv_silk == 2)
end)

local function queen_fight(s)
    local p, q, run = duo(s)
    for _, mob in ipairs(run.runtime.mobs) do mob.components.health:DoDelta(-500) end
    s.flush()
    for i = 1, 3 do
        q.Physics:Teleport(run.runtime.wicks[i].Transform:GetWorldPosition())
        run.config.rooms[2].tick(p, run)
    end
    s.flush()
    local queen = run.runtime.mobs[1]
    queen.Physics:Teleport(-5, 0, 0)
    local function tick(dt)
        s.time = s.time + dt
        run.config.rooms[3].tick(p, run)
    end
    return p, q, queen, tick, run
end

test("vigil: flight stays authoritative, swarm fans out and a moving queen is not pinned", function()
    local client = fixture(false)
    local replica = client.G.SpawnPrefab("fkv_queen")
    assert(not replica.components.health and not replica.fkv_flight and not replica.speed)
    local s = fixture(true)
    local p, _, run = duo(s)
    local a, b = run.runtime.mobs[1], run.runtime.mobs[2]
    assert(a.clip == "takeoff" and a.fkv_flight.angle ~= b.fkv_flight.angle)
    s.time = s.time + 1
    run.config.rooms[1].tick(p, run)
    assert(a.speed > 0 and b.speed > 0 and a.clip == "fly")
    a:PushEvent("healthdelta", { oldpercent = 1, newpercent = .7 })
    assert(a.clip == "hit")
    local _, _, queen, tick = queen_fight(fixture(true))
    tick(1)
    assert(queen.speed > 0 and queen.clip == "fly" and queen.Transform:GetWorldPosition() == -5)
end)

test("vigil: a telegraphed line sweeps once per member, then aims again", function()
    local s = fixture(true)
    local p, q, queen, tick = queen_fight(s)
    local outsider = s.player()
    local contacts = {}
    queen.components.combat.CanTarget = function() return true end
    for _, member in ipairs({ p, q, outsider }) do
        member.components.combat = { GetAttacked = function(_, source, amount)
            assert(source == queen and amount == 16)
            contacts[member] = (contacts[member] or 0) + 1
        end }
    end
    q.Physics:Teleport(-2, 0, 0)
    queen.components.health:DoDelta(-500)
    local f = queen.fkv_flight
    tick(.5)
    tick(.75)
    local leg, mark = f.leg, f.marks[1]
    assert(queen.clip == "charge" and mark:IsValid() and not leg.second)
    p.Physics:Teleport(0, 0, 3)
    tick(1)
    assert(queen.clip == "dive" and leg.tz == 0 and not contacts[p])
    queen.Physics:Teleport(-1.1, 0, 0)
    tick(.25)
    queen.Physics:Teleport(leg.tx, 0, leg.tz)
    tick(.25)
    assert(contacts[q] == 1 and not contacts[p] and not contacts[outsider])
    assert(not mark:IsValid() and f.leg.second and f.leg.tz > 3)
    mark = f.marks[1]
    p.fkv.run:fail("stop")
    assert(not mark:IsValid() and not queen:IsValid() and not q.fkv.run)
end)

test("vigil: stage three returns along the locked route and death clears warnings", function()
    local s = fixture(true)
    local p, _, queen, tick = queen_fight(s)
    queen.components.health:DoDelta(-900)
    tick(.5)
    tick(.75)
    local leg = queen.fkv_flight.leg
    p.Physics:Teleport(2, 0, 5)
    tick(1)
    queen.Physics:Teleport(leg.tx, 0, leg.tz)
    tick(.25)
    local back = queen.fkv_flight.leg
    assert(back.second and math.abs(back.tx-leg.x) < .001 and math.abs(back.tz-leg.z) < .001)
    local mark = queen.fkv_flight.marks[1]
    queen.components.health:DoDelta(-500)
    assert(queen.hidden and queen.speed == 0 and not mark:IsValid())
    s.flush()
    assert(p.fkv.wins == 1 and not queen:IsValid())
end)

test("vigil: water blocks a rush, lost targets stop movement, changing phases cancels the old lane", function()
    local s = fixture(true)
    local p, q, queen, tick = queen_fight(s)
    queen.components.health:DoDelta(-500)
    s.G.TheWorld.Map.IsOceanAtPoint = function(_, x) return x > -4 end
    tick(.5)
    tick(.75)
    local f = queen.fkv_flight
    assert(not f.leg and #f.marks == 0)
    s.G.TheWorld.Map.IsOceanAtPoint = noop
    tick(.5)
    local mark = f.marks[1]
    queen.components.health:DoDelta(-400)
    tick(.25)
    assert(f.phase == 3 and not mark:IsValid() and not f.leg)
    tick(.75)
    assert(f.leg)
    p:AddTag("playerghost")
    q:AddTag("notarget")
    tick(.25)
    assert(not f.leg and queen.speed == 0 and #f.marks == 0)
end)
