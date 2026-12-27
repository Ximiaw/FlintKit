local test = require("tests.test")
local mdst = require("mdst")
local Buff = require("mdst.buff")

local function actor()
    local inst = { events = {}, tasks = {} }
    function inst:IsValid() return not self.invalid end
    function inst:ListenForEvent(name, fn)
        assert(not self.events[name])
        self.events[name] = fn
    end
    function inst:RemoveEventCallback(name, fn)
        assert(self.events[name] == fn)
        self.events[name] = nil
    end
    function inst:DoTaskInTime(delay, fn)
        local task = { fn = fn, delay = delay }
        task.Cancel = function() self.tasks[task] = nil end
        self.tasks[task] = true
        return task
    end
    function inst:fire(delay)
        local task = assert(next(self.tasks))
        assert(not next(self.tasks, task) and task.delay == delay)
        task:Cancel()
        task.fn(self)
    end
    return inst
end

local function fixture(...)
    local adapter, world = Buff.adapter(), { ismastersim = true, time = 0 }
    local app = mdst.new({ GLOBAL = { GetTime = function() return world.time end, TheWorld = world } })
    app:use("buff", adapter, 24)
    for _, c in ipairs({...}) do app:add("buff", c) end
    app:finish()
    local inst = actor()
    return adapter:attach(inst), inst, world, adapter
end

test("buff preflight rejects bad and duplicate definitions without registering the first", function()
    for _, bad in ipairs({
        {id="a"}, {id="b", max_stacks=1.5}, {id="b", interval=2}, {id="b", on_tick=print},
        {id="b", duration=0}, {id="b", duration=false}, {id="b", policy="redo"}, {id="b", kind="unknown"},
        {id="b", on_change=true}, {id="b", persist=1}, {id="B"},
    }) do
        local a = Buff.adapter()
        local app = mdst.new({ GetTime = function() return 0 end }):use("buff", a, 24)
        app:add("buff", {id="a"}):add("buff", bad)
        test.raises("prepare buff[2]", function() app:finish() end)
        assert(not a.ctx and not next(a.definitions))
    end
end)

test("buff attachment isolates worlds, clients and entities", function()
    local ctl, inst, world, adapter = fixture({ id = "a" })
    assert(adapter:attach(inst) == ctl and ctl:apply("a"))
    local other = actor()
    world.ismastersim = false
    local client, why = adapter:attach(other)
    assert(not client and why == "client" and not next(other.events))
    assert(not ctl:apply("a") and not ctl:remove("a") and not ctl:load({}))
    world.ismastersim = true
    assert(adapter:attach(other):stacks("a") == 0)
    assert(ctl:stacks("a") == 1 and ctl:remaining("a") == math.huge)
    inst.events.onremove()
    assert(not next(inst.events) and not ctl:apply("a"))
    assert(adapter:attach(inst) ~= ctl)
    other.invalid = true
    assert(not adapter:attach(other))
end)

test("buff refresh caps stacks, preserves periodic progress and expires before a coincident tick", function()
    local changes, ticks, owner = {}, 0, actor()
    local ctl, inst, world = fixture({
        id = "ward", duration = 5, max_stacks = 3, interval = 2,
        on_change = function(_, stacks, old, why, from)
            changes[#changes + 1] = { stacks, old, why, from }
        end,
        on_tick = function(_, stacks, from)
            assert(stacks == 2 and (ticks > 0 or from == owner))
            if ticks > 0 then assert(from == nil) end
            ticks = ticks + 1
        end,
    })
    assert(ctl:apply("ward", owner))
    local stale = next(inst.tasks)
    world.time = 1
    local ok, n = ctl:apply("ward", owner, 9)
    assert(ok and n == 3 and ctl:remaining("ward") == 5)
    assert(ctl:remove("ward", 1) and ctl:stacks("ward") == 2)
    world.time = 2
    inst:fire(1)
    owner.invalid = true
    world.time = 4
    inst:fire(2)
    world.time = 5
    stale.fn(inst)
    assert(ctl:stacks("ward") == 2)
    world.time = 6
    inst:fire(2)
    assert(ticks == 2 and not next(inst.tasks) and ctl:remaining("ward") == 0)
    assert(changes[1][3] == "apply" and changes[2][3] == "refresh" and changes[3][3] == "remove")
    assert(changes[4][1] == 0 and changes[4][2] == 2 and changes[4][3] == "expire" and not changes[4][4])
end)

test("buff extension, keep, replacement, ignore and denied application", function()
    for policy, expected in pairs({
        extend = {8, 3}, keep = {3, 3}, replace = {5, 1}, ignore = {3, 2},
    }) do
        local ctl, _, world = fixture({
            id = "hex", policy = policy, duration = 5, max_stacks = 3,
            can_apply = function(_, _, n) return n < 4, "immune" end,
        })
        assert(not ctl:apply("missing"))
        test.raises("integer", function() ctl:apply("hex", nil, 1.5) end)
        local ok, why = ctl:apply("hex", nil, 4)
        assert(not ok and why == "immune")
        assert(ctl:apply("hex", nil, 2))
        world.time = 2
        assert(ctl:apply("hex") == (policy ~= "ignore"))
        assert(ctl:remaining("hex") == expected[1] and ctl:stacks("hex") == expected[2])
    end
end)

test("buff dispel, death, detach and tick that removes itself leave no tasks", function()
    local control
    local ctl, inst, world = fixture(
        {id="boon", duration=50},
        {id="curse", kind="debuff", dispellable=false, remove_on_death=true},
        {id="cold", kind="debuff"},
        {id="self", interval=1, on_tick=function() control:remove("self") end}
    )
    control = ctl
    assert(ctl:apply("self"))
    world.time = 1
    inst:fire(1)
    assert(not next(inst.tasks))
    for _, id in ipairs({"boon", "cold", "curse"}) do assert(ctl:apply(id)) end
    assert(ctl:dispel("debuff") == 1 and ctl:stacks("cold") == 0 and ctl:stacks("curse") == 1)
    inst.events.death()
    assert(ctl:stacks("curse") == 0 and ctl:stacks("boon") == 1)
    inst.events.onremove()
    ctl:detach()
    assert(not next(inst.tasks) and not next(inst.events) and not next(ctl:save()))
end)

test("buff snapshots preserve time to next pulse and discard stale sources, disabled and unknown ids", function()
    local seen
    local ctl, inst, world, adapter = fixture({
        id="regen", duration=10, interval=4,
        on_tick=function(_, n, from) assert(n == 1 and not from) seen = true end,
    }, {id="extra", persist=false}, {id="permanent"})
    assert(ctl:apply("regen", inst) and ctl:apply("extra") and ctl:apply("permanent"))
    world.time = 3
    local saved = ctl:save()
    assert(saved.regen.tick == 1 and saved.regen.remaining == 7 and not saved.extra and not saved.permanent.remaining)
    saved.regen.stacks, saved.unknown = 9, true
    world.time = 30
    local other = actor()
    local target = adapter:attach(other)
    assert(target:load(saved) and target:remaining("regen") == 7 and target:stacks("permanent") == 1)
    saved.regen.stacks = 0
    test.raises("stacks", function() target:load(saved) end)
    assert(target:stacks("regen") == 1)
    world.time = 31
    other:fire(1)
    assert(seen and target:load({}) and not next(other.tasks))
end)
