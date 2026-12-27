local kit = require("tests.kit")
local test = require("tests.test")
local Chain = kit("chain")
local Hooks = kit("hooks")
local Context = kit("context")
local Lanes = require("fk_relics.boss.lanes")
local setup = require("fk_relics.boss")

local function noop() end

local function schedule(_, _, callback)
    return { step = callback, Cancel = function(task) task.cancelled = true end }
end

local function entity()
    local transform = {
        x = 0, z = 0,
        GetWorldPosition = function(t) return t.x, 0, t.z end,
        SetPosition = function(t, x, _, z) t.x, t.z = x, z end,
        SetScale = noop, SetRotation = noop,
    }
    local health = {
        SetInvincible = function(h, flag) h.locked = flag end,
        SetPercent = function(h, pct) h.currenthealth = pct * 500 end,
        IsDead = function(h) return h.dead end,
    }
    return {
        Transform = transform, events = {}, tags = {},
        AnimState = { SetLightOverride = noop,
            SetBank = noop, PlayAnimation = noop, SetAddColour = noop, SetMultColour = noop },
        components = { inspectable = {}, health = health, combat = {
            externaldamagetakenmultipliers = { SetModifier = function(t, _, n) t.value = n end },
        } },
        ListenForEvent = function(it, name, fn) it.events[name] = fn end,
        AddChild = noop, DoPeriodicTask = schedule,
        DoTaskInTime = function(it, time, fn)
            if time == 0 then return fn(it) end
            return schedule(it, time, fn)
        end,
        AddTag = function(it, tag) it.tags[tag] = true end,
        RemoveTag = function(it, tag) it.tags[tag] = nil end,
        HasTag = function(it, tag) return it.tags[tag] end,
        IsValid = function(it) return not it.removed end,
        Remove = function(it) it.removed = true end,
    }
end

local function game()
    local hooks, counts, world = {}, {}, { ismastersim = true }
    world.PushEvent = noop
    world.Map = { IsPassableAtPoint = function() return true end }
    local G = {
        TheWorld = world, AllPlayers = {}, EQUIPSLOTS = { BODY = "body" },
        AddPrefabPostInit = function(name, fn) hooks[name] = fn end,
        SpawnPrefab = function(name)
            counts[name] = (counts[name] or 0) + 1
            return entity()
        end,
    }
    local ctx = Context.new(G)
    setup({
        add = function(_, kind, config)
            if kind == "hooks" then Hooks.prepare(ctx, config)() end
        end,
    }, G)
    local anchor = entity()
    hooks.archive_orchestrina_main(anchor)
    return anchor, G, hooks, counts
end

local function sample(n)
    local parts = {}
    for i = 1, n do parts[i] = { gem = i % 2 == 0 and "red" or "blue", hp = 500 } end
    return Chain.load({ parts = parts })
end

local function advance(arena)
    for _ = 1, 40 do
        if not arena.motion then break end
        arena.motion.step()
    end
    assert(arena.mode == "active" and not arena.motion)
end

test("archive hooks leave clients alone and replace both original server prefabs", function()
    local _, G, hooks = game()
    local client = entity()
    G.TheWorld.ismastersim = false
    for _, fn in pairs(hooks) do fn(client) end
    assert(client:IsValid() and not client.fk_arena)
    G.TheWorld.ismastersim = true
    for _, name in ipairs({ "archive_centipede", "archive_centipede_husk" }) do
        local it = entity()
        hooks[name](it)
        assert(not it:IsValid())
    end
end)

test("only living players wake the puzzle and a wounded survivor slides into the gap", function()
    local anchor, G, hooks = game()
    local player = entity()
    G.AllPlayers[1] = player
    player:AddTag("playerghost")
    local arena = anchor.fk_arena
    arena:tick()
    player:RemoveTag("playerghost")
    player.Transform.x = 11
    arena:tick()
    assert(arena.mode == "idle")
    player.Transform.x = 10
    arena:tick()
    assert(arena.mode == "emerging" and #arena.chain.parts == 200)
    arena.motion.step()
    assert(#arena.actors == 1 and arena.actors[1].components.health.locked)
    advance(arena)
    local first, second = arena.actors[1], arena.actors[2]
    assert(#arena.actors == 20 and not second.components.health.locked)
    second.components.health.currenthealth = 118
    second.events.healthdelta()
    first.events.death()
    assert(first.removed and #arena.actors == 20 and arena.actors[1] == second)
    local data = {}
    anchor:OnSave(data)
    anchor.events.onremove()
    assert(second.removed)
    local next_anchor = entity()
    hooks.archive_orchestrina_main(next_anchor)
    next_anchor:OnLoad(data)
    local next_arena = next_anchor.fk_arena
    assert(#next_arena.chain.parts == 199 and next_arena.mode == "idle")
    next_arena:wake()
    advance(next_arena)
    assert(next_arena.actors[1].components.health.currenthealth == 118)
end)

test("phase change aborts the warning and sends the exposed chain through the hole", function()
    local anchor, G = game()
    G.AllPlayers[1] = entity()
    local arena = anchor.fk_arena
    arena.chain = sample(151)
    arena:wake()
    advance(arena)
    for _ = 1, 4 do arena:tick() end
    local cast = assert(arena.cast)
    local survivor = arena.actors[2]
    arena.actors[1].events.death()
    assert(arena.mode == "retreat" and survivor.components.health.locked)
    assert(cast.task.cancelled and cast.markers[1].removed and arena.cast == nil)
    advance(arena)
    assert(survivor.removed and #arena.chain.parts == 150 and #arena.actors == 20)
end)

test("match ending a fight rewards only once, including across save and reload", function()
    local anchor, G, hooks, counts = game()
    local arena = anchor.fk_arena
    arena.chain = sample(4)
    arena.chain.parts[4].gem = "blue"
    local defeats = 0
    G.TheWorld.PushEvent = function(_, name, data)
        assert(name == "fk_archive_defeated" and data.anchor == anchor and data.score == 1)
        defeats = defeats + 1
    end
    arena:wake()
    advance(arena)
    local killed = arena.actors[2]
    killed.events.death()
    killed.events.death()
    assert(arena.mode == "won" and #arena.actors == 0 and not arena.hole and arena.check.cancelled)
    local data, copy = {}, entity()
    anchor:OnSave(data)
    hooks.archive_orchestrina_main(copy)
    copy:OnLoad(data)
    copy.fk_arena:wake()
    assert(copy.fk_arena.mode == "won" and defeats == 1 and counts.redgem == 1 and counts.purplegem == 1)
    assert(counts.fk_archive_heart == 1)
end)

test("lanes cover the square, follow the final centered positions and detect fast crossings", function()
    local path = Lanes.positions(sample(20), 1, 4)
    assert(path[3].x == 1 and path[3].z == -2 and path[13].x == 1 and path[13].z == 10)
    assert(path[8].x == 7 and path[8].z == 4 and path[18].x == -5 and path[18].z == 4)
    local player = entity()
    local line = Lanes.positions(sample(1), 0, 0)[1]
    line.gem, line.previous = "purple", {}
    player.Transform.x = 2
    assert(not Lanes.touches(line, player))
    player.Transform.x = -2
    assert(Lanes.touches(line, player) and not Lanes.touches(line, player))
    player.Transform.z = 8
    player.Transform.x = 0
    assert(not Lanes.touches(line, player))
end)

test("all six effects apply to their components and repeated earthquakes renew one slow", function()
    local player = entity()
    local c = player.components
    c.health.DoFireDamage = function(_, value, _, instant) assert(instant) c.fire = value end
    c.freezable = { AddColdness = function(_, value) c.cold = value end }
    c.locomotor = {
        SetExternalSpeedMultiplier = function(_, _, key, value) c[key] = value end,
        RemoveExternalSpeedMultiplier = function(_, _, key) c[key] = nil end,
    }
    c.health.DoDelta = function(_, value, _, reason, _, _, bypass)
        c[reason] = value
        if reason == "fk_archive_laser" then assert(bypass) end
    end
    c.sanity = { DoDelta = function(_, value) c.san = value end }
    for _, gem in ipairs({ "red", "blue", "orange", "yellow", "green", "purple" }) do
        Lanes.apply(gem, player, player)
    end
    assert(c.fire == 25 and c.cold == 4 and c.san == -18)
    assert(c.fk_archive_laser == -25 and c.fk_archive_spores == -10 and c.fk_archive_quake == .55)
    local slow = player.fk_quake_task
    Lanes.apply("orange", player, player)
    assert(slow.cancelled and slow ~= player.fk_quake_task)
    player.fk_quake_task.step(player)
    assert(not player.fk_quake_task and not c.fk_archive_quake)
end)

test("spore lane warns first, ticks three times and cleans up", function()
    local anchor, G = game()
    local player, hits = entity(), 0
    player.components.health.DoDelta = function() hits = hits + 1 end
    G.AllPlayers[1] = player
    local arena = anchor.fk_arena
    arena.chain = sample(1)
    arena.chain.parts[1].gem = "green"
    arena:wake()
    advance(arena)
    for _ = 1, 4 do arena:tick() end
    local cast = arena.cast
    for _ = 1, 7 do cast.task.step() end
    assert(hits == 0)
    cast.task.step()
    assert(hits == 1)
    for _ = 1, 24 do cast.task.step() end
    assert(hits == 3 and not arena.cast and cast.markers[1].removed)
end)

test("a missed match accelerates volleys, a successful match delays them and clears rage", function()
    local anchor, G = game()
    local arena = anchor.fk_arena
    local player = entity()
    G.AllPlayers[1] = player
    player.components.talker = { Say = function(t, msg) t.last = msg end }
    arena.chain = sample(20)
    for _, i in ipairs({ 1, 2, 4 }) do arena.chain.parts[i].gem = "green" end
    arena:wake()
    advance(arena)
    assert(arena.actors[3].components.combat.externaldamagetakenmultipliers.value == 4)
    assert(arena.actors[3].components.inspectable.descriptionfn():find("四倍"))
    assert(arena.actors[1].components.combat.externaldamagetakenmultipliers.value == 1)
    for _ = 1, 3 do arena.actors[#arena.actors].events.death() end
    assert(player.components.talker.last:find("错过") and arena.trial.rage == 2)
    for _ = 1, 4 do arena:tick() end
    assert(arena.cooldown == 4)
    arena.actors[3].events.death()
    assert(arena.trial.score == 1 and arena.trial.rage == 0 and arena.cooldown == 6)
    assert(player.components.talker.last:find("连消"))
    assert(arena.actors[1].components.combat.externaldamagetakenmultipliers.value == 2)
    arena.actors[1].events.death()
    assert(arena.trial.rage == 0)
end)

test("one surviving player prevents rollback, leaving locks the boss and timeout resets only this stage", function()
    local anchor, G, hooks, counts = game()
    local arena = anchor.fk_arena
    local player, ghost = entity(), entity()
    ghost:AddTag("playerghost")
    G.AllPlayers = { ghost, player }
    arena.chain = sample(151)
    arena:wake()
    advance(arena)
    arena.actors[1].events.death()
    advance(arena)
    local expected, score = #arena.chain.parts, arena.trial.bank
    assert(counts.thulecite == 1)
    arena.actors[1].events.death()
    for _ = 1, 31 do arena:tick() end
    assert(#arena.chain.parts < expected and arena.absent == 0)
    player.Transform.x = 13
    for _ = 1, 29 do arena:tick() end
    assert(arena.actors[1].components.health.locked)
    player.Transform.x = 11
    arena:tick()
    assert(not arena.actors[1].components.health.locked and arena.absent == 0)
    local data, next_anchor = {}, entity()
    anchor:OnSave(data)
    hooks.archive_orchestrina_main(next_anchor)
    next_anchor:OnLoad(data)
    local restored = next_anchor.fk_arena
    assert(restored.trial.score == arena.trial.score and restored.trial.rage == arena.trial.rage)
    restored:wake()
    advance(restored)
    player.components.health.dead = true
    for _ = 1, 30 do restored:tick() end
    assert(restored.mode == "idle" and #restored.actors == 0 and restored.hole == nil)
    assert(#restored.chain.parts == expected and restored.trial.score == score)
    restored:wake()
    advance(restored)
    restored.actors[1].events.death()
    assert(counts.thulecite == 1 and counts.nightmarefuel == 1)
end)

test("archive: incomplete records cannot restore partial progress", function()
    local anchor = game()
    local arena = anchor.fk_arena
    local chain = sample(92):save()
    anchor:OnLoad({ fk_archive = chain })
    anchor:OnLoad({ fk_trial = {} })
    assert(not arena.chain and not arena.trial)
    test.raises("checkpoint", function() anchor:OnLoad({ fk_archive = chain, fk_trial = {} }) end)
    assert(not arena.chain and not arena.trial)
    arena:wake()
    assert(#arena.chain.parts == 200 and arena.trial.score == 0)
end)

test("rewards search for a walkable patch near a puzzle on the edge of the cave", function()
    local anchor, G = game()
    local arena = anchor.fk_arena
    arena.chain = sample(1)
    arena:wake()
    advance(arena)
    local drop = {}
    local spawn = G.SpawnPrefab
    G.SpawnPrefab = function(name)
        local item = spawn(name)
        drop[name] = item
        return item
    end
    G.TheWorld.Map.IsPassableAtPoint = function(_, x) return x > 3 end
    arena.actors[1].events.death()
    assert(drop.fk_archive_heart.Transform.x > 3 and drop.bluegem.Transform.x > 3)
end)
