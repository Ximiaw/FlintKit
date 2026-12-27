local test = require("tests.test")
local regimes = require("mdst.regimes")

-- 只模拟规则涉及的地图查询、时钟和实体，生命周期由真正的世界控制器驱动。
local function fixture()
    local world = {
        ismastersim = true, state = { moonphase = "quarter", iswaxingmoon = false },
        segs = { day = 10, dusk = 4, night = 2 }, Map = {},
        HasTag = function() return false end,
    }
    world.net = { components = { clock = { OnSave = function() return { segs = world.segs } end } } }
    function world:PushEvent(name, data)
        if name == "ms_setclocksegs" then self.segs = data end
        if name == "ms_setmoonphase" then
            self.state.moonphase = data.moonphase
            self.state.iswaxingmoon = data.iswaxing
        end
    end
    function world.Map:IsPassableAtPoint() return not self.blocked end
    function world.Map:IsOceanAtPoint() return self.ocean end
    local G = {
        TheWorld = world, TheSim = {}, TUNING = { TOTAL_DAY_TIME = 32 },
        Asset = function(_, file) return file end, SpringGrowthMod = function(n) return n / 2 end,
    }
    local defs, hooks, tags, ents = {}, {}, {}, {}
    require("fk_relics.ecology")({ add = function(_, kind, value)
        if kind == "regimes" then defs[value.id] = value
        elseif kind == "hooks" then hooks[value.target or value.kind] = value.fn
        elseif kind == "prefabs" then tags[value.prefab_name] = value.tags[2] end
    end }, G)
    local function spawn(name)
        local e = {
            prefab = name, GUID = #ents + 1, components = {}, Transform = {}, events = {},
            tags = { [tags[name] or name] = true },
        }
        function e:IsValid() return not self.removed end
        function e:Remove() self.removed = true end
        function e:HasTag(tag) return self.tags[tag] end
        function e:ListenForEvent(id, fn) self.events[id] = fn end
        function e:PushEvent(id, data) if self.events[id] then self.events[id](self, data) end end
        function e.Transform:GetWorldPosition() return self.x or 0, 0, self.z or 0 end
        function e.Transform:SetPosition(x, _, z) self.x, self.z = x, z end
        ents[#ents + 1] = e
        return e
    end
    G.SpawnPrefab = spawn
    G.TheSim.FindEntities = function(_, x, _, z, r, required, _, any)
        local result = {}
        for _, ent in ipairs(ents) do
            local a, _, b = ent.Transform:GetWorldPosition()
            if ent:IsValid() and (a - x)^2 + (b - z)^2 <= r^2 then
                for _, tag in ipairs(required or any) do
                    if ent:HasTag(tag) then result[#result + 1] = ent break end
                end
            end
        end
        return result
    end

    local p = spawn("player")
    p.userid = "a"
    p.sg = { HasStateTag = function(_, name) return p.activity == name end }
    p.components.sanity = {
        DoDelta = function(_, value) p.san = (p.san or 0) + value end,
        EnableLunacy = function(_, active, src) assert(src == "fk_full_moon") p.lunar = active end,
    }
    p.components.locomotor = {
        SetExternalSpeedMultiplier = function(_, owner, _, value) assert(owner == p) p.speed = value end,
        RemoveExternalSpeedMultiplier = function() p.speed = nil end,
    }
    p.components.health = {
        DoDelta = function(_, value) p.hp = (p.hp or 100) + value end,
        IsDead = function() return p.dead end,
    }
    hooks.player(p)
    local c = regimes.controller(world)
    c:Configure(defs, function() return p.absent and {} or { p } end)
    return world, c, p, hooks, spawn
end

local function advance(c, seconds)
    for _ = 1, seconds do c:Tick() end
end

test("day: pollen spreads once, fatigue survives reload, rest and switch clear effects", function()
    local w, c, p = fixture()
    c:Set("day")
    assert(w.segs.day == 16)
    advance(c, 6)
    local pollen = w._fk_fields[1].inst
    assert(#w._fk_fields == 2 and p.san == -2)
    advance(c, 10)
    assert(p.speed == 0.75 and not pollen:IsValid())
    local saved = c:OnSave()
    assert(saved.state.fatigue.a.fatigued)
    c:Set(nil)
    assert(not p.speed and w.segs.day == 10 and not w._fk_fields)
    c:Set(saved.id, saved.state)
    c:Tick()
    assert(p.speed == 0.75)
    p.activity = "idle"
    advance(c, 11)
    assert(not p.speed)
    p.activity = nil
    advance(c, 16)
    assert(p.speed == 0.75)
    p.activity = "tent"
    c:Tick()
    assert(not p.speed)
end)

test("night: deduplicated growth hooks, client exclusion, spring and season rollover", function()
    local w, c, _, hooks, spawn = fixture()
    local plant = spawn("plant")
    plant.GUID = 8
    local elapsed = 0
    local grow = {
        IsGrowing = function() return true end, IsPaused = function() return false end,
        ExtendGrowTime = function(_, t) elapsed = elapsed + t end,
    }
    local pick = { task = true, targettime = 90 }
    function pick:Pause() self.pause_time = self.targettime end
    function pick:Resume() self.targettime = self.pause_time / 2 end
    plant.components = { growable = grow, pickable = pick }
    w.ismastersim = false
    hooks.growable(grow, plant)
    w.ismastersim = true
    c:Set("night")
    advance(c, 8)
    assert(elapsed == 0 and w.segs.night == 16)
    hooks.growable(grow, plant)
    hooks.pickable(pick, plant)
    w.segs = { day = 5, dusk = 6, night = 5 }
    advance(c, 8)
    assert(elapsed == 4 and pick.targettime == 94 and w.segs.night == 16)
    plant:Remove()
    c:Tick()
    assert(elapsed == 4)
    c:Set(nil)
    assert(w.segs.night == 5)
end)

test("moon: avoids ocean, maintains phase, releases transient trees but preserves caught moth", function()
    local w, c, p = fixture()
    w.Map.ocean = true
    c:Set("moon")
    c:Tick()
    assert(#w._fk_fields == 0 and w.state.moonphase == "full" and p.lunar)
    w.Map.ocean = false
    w.state.moonphase = "new"
    advance(c, 20)
    local tree, moth = w._fk_fields[1].inst, w._fk_fields[2].inst
    assert(tree.prefab == "moon_tree_short" and moth.prefab == "moonbutterfly")
    assert(not moth.persists and w.state.moonphase == "full")
    moth:PushEvent("onputininventory")
    assert(moth.persists)
    p.absent = true
    c:Tick()
    assert(not p.lunar)
    c:Set(nil)
    assert(not tree:IsValid() and moth:IsValid())
    assert(w.state.moonphase == "quarter" and w.state.iswaxingmoon == false)
end)

test("life: attacks and gathering trigger thorns only around living protected plants", function()
    local w, c, p, _, spawn = fixture()
    local plant = spawn("plant")
    c:Set("life")
    c:Tick()
    assert(#w._fk_fields == 2)
    p:PushEvent("onattackother")
    assert(p.hp == 92)
    p.Transform:SetPosition(8, 0, 0)
    p:PushEvent("onattackother")
    assert(p.hp == 92)
    p:PushEvent("working", { target = plant })
    p:PushEvent("picksomething", { object = plant })
    assert(p.hp == 76)
    p.tags.playerghost = true
    p:PushEvent("working", { target = plant })
    assert(p.hp == 76)
    p.tags.playerghost = nil
    plant:Remove()
    c:Tick()
    assert(#w._fk_fields == 0)
    p:PushEvent("picksomething", { object = plant })
    spawn("plant")
    advance(c, 5)
    assert(#w._fk_fields == 2)
    c:Set(nil)
    p.Transform:SetPosition(0, 0, 0)
    p:PushEvent("onattackother")
    assert(p.hp == 76 and not w._fk_fields)
end)

test("night: external timers are delayed only while actively growing", function()
    local _, c, _, hooks, spawn = fixture()
    local plant = spawn("plant")
    plant.left = 50
    local pick = {
        useexternaltimer = true,
        regentimerexists = function(inst) return inst.left ~= nil end,
        getregentimertime = function(inst) return inst.left end,
        setregentimertime = function(inst, value) inst.left = value end,
    }
    plant.components.pickable = pick
    hooks.pickable(pick, plant)
    c:Set("night")
    advance(c, 8)
    assert(plant.left == 54)
    pick.paused = true
    advance(c, 8)
    pick.paused, plant.tags.withered = false, true
    advance(c, 8)
    plant.tags.withered, pick.cycles_left = false, 0
    advance(c, 8)
    assert(plant.left == 54)
    pick.cycles_left, plant.left = 4, nil
    advance(c, 8)
    assert(not plant.left)
end)
