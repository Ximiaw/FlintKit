local test = require("tests.test")
local mdst = require("mdst")
local AI = require("mdst.ai")

local function actor(x)
    local inst = { x = x, events = {}, tags = {}, components = {} }
    function inst:IsValid() return not self.removed end
    function inst:HasTag(tag) return self.tags[tag] end
    function inst:GetDistanceSqToInst(other) return (self.x - other.x)^2 end
    function inst:ListenForEvent(k, fn) assert(not self.events[k]) self.events[k] = fn end
    function inst:RemoveEventCallback(k, fn) assert(self.events[k] == fn) self.events[k] = nil end
    function inst:DoPeriodicTask(dt, fn)
        assert(not self.task and dt == .25)
        self.task = { step = fn, Cancel = function(t) t.cancelled = true end }
        return self.task
    end
    return inst
end

local function config(tree)
    return {
        id = "guardian", initial = "idle",
        states = {
            idle = { tree = tree or { kind = "transition", to = "guard" } },
            guard = { tree = { kind = "action", fn = function() return true end } },
        },
    }
end

local function register(c)
    local clock = { time = 0 }
    local g = { TheWorld = { ismastersim = true }, GetTime = function() return clock.time end, AllPlayers = {} }
    local ai = AI.adapter()
    local app = mdst.new({ GLOBAL = g }):use("ai", ai, 27)
    app:add("ai", c):prepare()
    assert(not next(ai.definitions))
    app:finish()
    return ai, clock, g
end

test("AI: invalid declarations, cyclic trees and missing links leave no registry or task", function()
    for _, bad in ipairs({
        function(c) c.id = "guardian" end,
        function(c) c.initial = "missing" end,
        function(c) c.states.idle.tree.to = "missing" end,
        function(c) c.states.idle.tree = { kind = "wait", seconds = 0 } end,
        function(c) c.states.idle.tree = { kind = "selector", children = {} } end,
        function(c) c.states.guard.enter = false end,
        function(c)
            local t = { kind = "sequence" }
            t.children = { t }
            c.states.idle.tree = t
        end,
    }) do
        local ai, c = AI.adapter(), config()
        c.id = "other"
        bad(c)
        local app = mdst.new({ GetTime = function() return 0 end }):use("ai", ai)
        app:add("ai", config()):add("ai", c)
        test.raises("prepare ai[2]", function() app:finish() end)
        assert(not next(ai.definitions))
    end
end)

test("AI: scored targeting breaks ties by distance and removes dead, hidden and distant candidates", function()
    local a, b, far = actor(1), actor(7), actor(17)
    local c = config()
    c.candidates = function() return { b, far, a } end
    c.score = function(_, target) return target.score or 0 end
    c.filter = function(_, target) return not target.hidden end
    local ai = register(c)
    local brain = ai:attach(actor(0), "guardian")
    assert(brain:pick() == a)
    b.score, far.score = 2, 3
    assert(brain:pick() == b)
    b.hidden = true
    assert(brain:pick() == a)
    a.tags.playerghost = true
    assert(not brain:pick())
    b.hidden, b.components.health = nil, { IsDead = function() return true end }
    assert(not brain:pick())
    far.x = 16
    assert(brain:pick() == far)
    far.removed = true
    assert(not brain:pick())
end)

test("AI: reactive interruption resets waits, chained waits run once and transitions stop old branches", function()
    local function ready(_, target) return target end
    local tree = { kind = "selector", children = {
        { kind = "sequence", children = {
            { kind = "condition", fn = ready },
            { kind = "wait", seconds = 2 },
            { kind = "wait", seconds = 1 },
            { kind = "transition", to = "guard" },
            { kind = "action", fn = function() error("stale action") end },
        } },
        { kind = "action", fn = function(_, _, agent) agent.memory.fallback = true end },
    } }
    local c, entered, exited = config(tree), 0, 0
    c.states.guard.enter = function(_, previous, agent)
        assert(previous == "idle" and not agent:transition("idle"))
        entered = entered + 1
    end
    c.states.idle.exit = function(_, next_state) assert(next_state == "guard") exited = exited + 1 end
    local ai, clock, g = register(c)
    tree.children[1] = {}
    local inst, player = actor(0), actor(4)
    local brain = ai:attach(inst, "guardian")
    g.AllPlayers[1] = player
    assert(brain:tick() == "running" and brain.target == player)
    clock.time = 1
    player.tags.INLIMBO = true
    assert(brain:tick() and brain.memory.fallback)
    player.tags.INLIMBO = nil
    clock.time = 3
    assert(brain:tick() == "running")
    clock.time = 5
    assert(brain:tick() == "running")
    clock.time = 6
    inst.task.step()
    assert(brain.state == "guard" and brain:elapsed() == 0 and entered == 1 and exited == 1)
end)

test("AI: cooldown per entity, manual ticks, reentry and interrupted actions", function()
    local c = config({ kind = "cooldown", seconds = 3, child = {
        kind = "action", fn = function(_, _, agent)
            assert(not agent:tick())
            agent.memory.calls = (agent.memory.calls or 0) + 1
            if agent.memory.calls == 1 then return "running" end
        end,
    } })
    c.manual = true
    local ai, clock = register(c)
    local inst = actor(0)
    local a, b = ai:attach(inst, "guardian"), ai:attach(actor(2), "guardian")
    assert(not inst.task and a:tick() == "running" and a:tick() and not a:tick())
    assert(b:tick() == "running" and a.memory.calls == 2 and b.memory.calls == 1)
    clock.time = 3
    assert(a:tick() and a.memory.calls == 3)
end)

test("AI: client isolation, idempotent attach, death and detach", function()
    local ai, _, g = register(config())
    local inst = actor(0)
    g.TheWorld.ismastersim = false
    local controller, reason = ai:attach(inst, "guardian")
    assert(not controller and reason == "client" and not next(inst.events))
    g.TheWorld.ismastersim = true
    controller = ai:attach(inst, "guardian")
    assert(ai:attach(inst, "guardian") == controller)
    inst.events.death()
    controller:detach()
    assert(inst.task.cancelled and not next(inst.events) and not controller:tick())
    assert(not ai.instances[inst])
end)
