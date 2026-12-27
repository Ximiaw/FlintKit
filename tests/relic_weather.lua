local test = require("tests.test")
local weather = require("fk_relics.weather")

local function entity(x, z)
    local obj = { components = {}, x = x or 0, z = z or 0 }
    obj.Transform = {
        GetWorldPosition = function() return obj.x, 0, obj.z end,
        GetRotation = function() return 0 end,
        SetPosition = function(_, px, _, pz) obj.x, obj.z = px, pz end,
    }
    obj.AnimState = { SetMultColour = function() end }
    function obj:IsValid() return not self.removed end
    function obj:Remove() self.removed = true end
    function obj:GetDistanceSqToPoint(px, _, pz) return (px - self.x)^2 + (pz - self.z)^2 end
    function obj:DoTaskInTime(_, fn) self.task = fn end
    function obj:DoPeriodicTask(_, fn) self.periodic = fn end
    obj.SetSize = function(_, size, drop) assert(size == "small" and drop == 0) end
    function obj:HasTag(tag) return self[tag] end
    return obj
end

local function fixture()
    local app = { hooks = {}, regimes = {}, prefabs = {} }
    function app:add(kind, config)
        self[kind][config.target or config.id or config.prefab_name] = config
    end
    local world, net, player = entity(), entity(), entity()
    world.ismastersim, world.net, world.precip = true, net, "dynamic"
    local G = {
        TheWorld = world, TheSim = {}, AllPlayers = { player }, spawned = {},
        ACTIONS = { MINE = "mine" }, CAMERASHAKE = { FULL = 1 },
        WORLD_TILES = { OCEAN_ICE = 3, OCEAN_COASTAL = 2, OCEAN_COASTAL_SHORE = 4 },
        Vector3 = function(x, _, z) return {x, z} end,
        ShakeAllCameras = function() world.shaken = true end,
        net_tinybyte = function()
            return {
                set = function(_, v) net.mode = v end,
                value = function() return net.mode end,
            }
        end,
    }
    player.components = {
        moisture = { DoDelta = function(_, amt) player.wet = amt end },
        health = { DoDelta = function(_, amt) player.delta = amt end },
        locomotor = {
            SetExternalSpeedMultiplier = function(_, _, key, amt) player[key] = amt end,
            RemoveExternalSpeedMultiplier = function(_, _, key) player[key] = nil end,
        },
    }
    net.components.weather = { OnSave = function() return { precipmode = world.precip } end }
    net.components.worldtemperature = {
        SetTemperatureMod = function(_, a, b) net.mult, net.offset = a, b end,
    }
    function net:ListenForEvent(event, fn) self[event] = fn end
    function world:PushEvent(name, arg)
        if name == "ms_setprecipitationmode" then self.precip = arg end
        if name == "ms_sendlightningstrike" then self.strike = arg end
    end
    world.Map = {
        GetPlatformAtPoint = function() return world.boat end,
        IsPassableAtPoint = function() return true end,
        GetTileCoordsAtPoint = function() return 0, 0 end,
        GetTileCenterPoint = function(_, tx, ty) return tx * 4, 0, ty * 4 end,
        GetTile = function(_, tx, ty) return ty == 0 and world.tiles[tx] or 1 end,
    }
    world.tiles = { [1] = 2, [2] = 3 }
    world.components.worldwind = { GetWindAngle = function() return world.direction or 0 end }
    world.components.undertile = {}
    world.components.oceanicemanager = {
        CreateIceAtTile = function(_, tx, ty)
            assert(tx == 1 and ty == 0)
            world.tiles[1] = 3
            return true
        end,
        QueueDestroyForIceAtPoint = function(_, x, _, z, data)
            assert(x == 4 and z == 0 and data.silent)
            world.tiles[1] = 2
        end,
    }
    G.TheSim.FindEntities = function(_, _, _, _, _, tags)
        if tags and tags[1] == "player" then return { player } end
        if tags and tags[1] == "_inventoryitem" then return { world.loose } end
        return tags and {} or { world.plant }
    end
    G.SpawnPrefab = function(name)
        local obj = entity()
        obj.prefab = name
        G.spawned[name] = obj
        obj.components.workable = {
            SetWorkAction = function(_, action) assert(action == "mine") end,
            SetWorkLeft = function(_, count) assert(count == 2) end,
            SetOnFinishCallback = function(_, fn) obj.mine = fn end,
        }
        obj.components.combat = { SetTarget = function(_, target) obj.target = target end }
        if app.prefabs[name] then app.prefabs[name].master_postinit(obj) end
        return obj
    end
    weather(app, G)
    app.hooks.forest_network.fn(net)
    local controller = require("mdst.regimes").controller(world)
    controller:Configure(app.regimes, function() return G.AllPlayers end)
    return G, world, controller, player, app.hooks
end

test("weather: server heat, eruption, native smolder and previous precipitation after resume", function()
    local G, w, c = fixture()
    w.precip = "always"
    local fuel = {
        IsBurning = function() return false end, IsSmoldering = function() return false end,
        StartWildfire = function(self) self.smoldered = true end,
    }
    w.plant = { components = { burnable = fuel } }
    c:Set("volcano")
    assert(w.net.offset == 95 and w.net.mult == 0 and w.net.mode == 1 and w.precip == "never")
    w.fk_regime_state.elapsed = 59
    c:Tick()
    assert(w.shaken and fuel.smoldered and G.spawned.shadowmeteor)
    local _, resumed, controller = fixture()
    resumed.precip = "never"
    controller:OnLoad(c:OnSave())
    controller:OnPostInit()
    assert(resumed.fk_regime_state.elapsed == 60)
    controller:Set(nil)
    assert(resumed.precip == "always" and resumed.net.mult == 1 and resumed.net.offset == 0)
end)

test("weather: coastal tile ownership, boats, mining cooldown, marker recovery and cleanup", function()
    local G, w, c, p = fixture()
    c:Set("frost")
    w.boat = true
    for _ = 1, 4 do c:Tick() end
    assert(w.tiles[1] == 2 and w.net.offset == -35 and p.fk_weather < 1)
    w.boat = false
    for _ = 1, 4 do c:Tick() end
    assert(w.tiles[1] == 3 and w.tiles[2] == 3)
    local hail = G.spawned.fk_hail
    for _ = 1, 10 do hail.periodic() end
    assert(hail.removed and p.delta == -8)
    local vein = G.spawned.fk_frost_vein
    vein:mine()
    assert(vein.removed and w.tiles[1] == 2)
    for _ = 1, 44 do c:Tick() end
    assert(w.tiles[1] == 2)
    c:Tick()
    assert(w.tiles[1] == 3)
    local _, resumed, controller = fixture()
    resumed.tiles[1] = 3
    controller:OnLoad(c:OnSave())
    controller:OnPostInit()
    controller:Tick()
    local marker = resumed.fk_veins["1:0"]
    assert(marker and marker:IsValid())
    controller:Set(nil)
    assert(marker.removed and resumed.tiles[1] == 2 and resumed.tiles[2] == 3)
end)

test("weather: frost torch intercepts light and melee, protects picked items and cancels pending changes", function()
    local G, _, c, _, hooks = fixture()
    local function vanilla() return "lit" end
    local torch = { components = {
        lighter = { Light = vanilla },
        weapon = { onattack = vanilla, SetOnAttack = function(self, fn) self.onattack = fn end },
    } }
    hooks.torch.fn(torch)
    local log = entity()
    log.prefab = "log"
    log.components.inventoryitem = {}
    log.components.burnable = { IsBurning = function() return false end }
    local light, attack = torch.components.lighter, torch.components.weapon.onattack
    assert(light:Light(log) == "lit")
    c:Set("frost")
    assert(not attack(torch, nil, log))
    log.INLIMBO = true
    log:task()
    assert(not log.removed)
    log.INLIMBO = false
    light:Light(log)
    c:Set(nil)
    log:task()
    assert(not log.removed and attack(torch, nil, log) == "lit")
    c:Set("frost")
    light:Light(log)
    log:task()
    assert(log.removed and G.spawned.charcoal and G.spawned.shadow_puff)
end)

test("weather: storm puddles, lightning, hostile tree, wind and cleanup", function()
    local _, w, c, p = fixture()
    c:Set("storm")
    assert(w.precip == "always" and w.net.offset == 22)
    w.loose = entity()
    w.loose.components.inventoryitem = { SetLanded = function(_, landed) w.landed = landed end }
    w.loose.Physics = {
        IsActive = function() return true end,
        GetMass = function() return 1 end,
        SetVel = function(_, vx) w.vx = vx end,
    }
    for _ = 1, 5 do c:Tick() end
    assert(p.fk_weather > 1 and w.vx > 0 and w.landed == false)
    w.direction = 180
    for _ = 6, 90 do c:Tick() end
    assert(w.vx < 0)
    local puddle = next(w.fk_puddles)
    local tree = w.fk_trunk
    assert(tree.target == p and w.strike and puddle and p.wet == 3 and p.fk_weather < 1)
    c:Set(nil)
    assert(puddle.removed and tree.removed and not p.fk_weather and w.precip == "dynamic")
end)

test("weather: remote clients consume the synchronized temperature mode without running the controller", function()
    local _, w, _, _, hooks = fixture()
    w.ismastersim = false
    hooks.forest_network.fn(w.net)
    w.net.mode = 2
    w.net.fk_climate_dirty()
    assert(w.net.offset == -35 and not w.fk_regime)
    w.net.mode = 0
    w.net.fk_climate_dirty()
    assert(w.net.mult == 1 and w.net.offset == 0)
end)
