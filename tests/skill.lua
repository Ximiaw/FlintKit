local test = require("tests.test")
local mdst = require("mdst")
local Skill = require("mdst.skill")

local function actor()
    local inst = { events = {}, components = {} }
    function inst:IsValid() return not self.invalid end
    function inst:HasTag(tag) return self[tag] end
    function inst:ListenForEvent(name, fn)
        self.events[name] = self.events[name] or {}
        table.insert(self.events[name], fn)
    end
    function inst:RemoveEventCallback(name, fn)
        local list = self.events[name]
        for i, cb in ipairs(list) do
            if cb == fn then
                table.remove(list, i)
                if #list == 0 then self.events[name] = nil end
                return
            end
        end
        error("unknown listener")
    end
    function inst:emit(name, data)
        for _, fn in ipairs(self.events[name] or {}) do fn(self, data) end
    end
    for name, field in pairs({health="currenthealth", hunger="current", sanity="current"}) do
        local key, event = field, name .. "delta"
        local item = { [key] = 10 }
        function item:DoDelta(delta)
            self[key] = self[key] + delta
            inst:emit(event)
        end
        inst.components[name] = item
    end
    function inst.components.health:IsDead() return self.currenthealth <= 0 end
    function inst.components.health:IsInvincible() return self.invincible end
    return inst
end

local function fixture(...)
    local adapter, world = Skill.adapter(), { ismastersim = true, time = 0 }
    local app = mdst.new({ GLOBAL = { GetTime = function() return world.time end, TheWorld = world } })
    app:use("skill", adapter, 25)
    for _, c in ipairs({...}) do app:add("skill", c) end
    app:finish()
    local inst = actor()
    return adapter:attach(inst), inst, world, adapter
end

test("skill preflight checks callback, event, cost, cooldown, flags and duplicate id before registration", function()
    for _, bad in ipairs({
        { id="dash", cast=print }, { id="bad" }, { id="bad", cast=print, cost={ mana=1 } },
        { id="bad", cast=print, cost={ hunger=-1 } }, { id="bad", cast=print, enabled=0 },
        { id="bad", cast=print, cooldown=math.huge }, { id="bad", cast=print, event="onremove" },
        { id="bad", cast=print, event=false }, { id="bad", cast=print, can_cast=42 },
    }) do
        local a = Skill.adapter()
        local app = mdst.new({ GetTime = function() return 0 end }):use("skill", a, 25)
        app:add("skill", { id="dash", cast=print }):add("skill", bad)
        test.raises("prepare skill[2]", function() app:finish() end)
        assert(not a.ctx and not next(a.definitions))
    end
end)

test("skill client, ghost, dead and removed users cannot trigger skills", function()
    local ctl, inst, world, adapter = fixture({ id="run", cast=function() error("cannot fire") end })
    assert(ctl == adapter:attach(inst))
    local other = actor()
    world.ismastersim = false
    local remote, why = adapter:attach(other)
    assert(not remote and why == "client" and not next(other.events))
    assert(not ctl:cast("run") and not ctl:load({}))
    world.ismastersim = true
    inst.playerghost = true
    assert(not ctl:cast("run"))
    inst.playerghost = nil
    inst.components.health.currenthealth = 0
    assert(not ctl:cast("run") and not ctl:cast("unknown"))
    inst:emit("onremove")
    assert(not next(inst.events) and not ctl:cast("run"))
    ctl:detach()
    assert(adapter:attach(inst) ~= ctl)
end)

test("skill previews and checks all resources before charging and starting cooldown", function()
    local cost, used = { hunger=3, sanity=1, health=2 }, 0
    local ctl, inst, world = fixture({
        id="ward", cooldown=5, cost=cost,
        can_cast=function(_, data) return data.ready, "blocked" end,
        cast=function(_, data) used = used + data.count end,
    })
    cost.health = 100
    local input = { ready=true, count=2 }
    local ok, why = ctl:cast("ward", {})
    assert(not ok and why == "blocked")
    local c = inst.components
    c.health.currenthealth = 2
    ok, why = ctl:cast("ward", input)
    assert(not ok and why == "health")
    c.health.currenthealth = 10
    c.sanity.current = 0
    ok, why = ctl:cast("ward", input)
    assert(not ok and why == "sanity" and c.hunger.current == 10 and c.health.currenthealth == 10)
    c.sanity.current = 10
    assert(ctl:can_cast("ward", input) and c.sanity.current == 10 and used == 0)
    assert(ctl:cast("ward", input) and used == 2)
    assert(c.health.currenthealth == 8 and c.hunger.current == 7 and c.sanity.current == 9)
    world.time = 4
    ok, why = ctl:cast("ward", input)
    assert(not ok and why == "cooldown" and ctl:remaining("ward") == 1)
    world.time = 5
    assert(ctl:cast("ward", input) and used == 4)
    assert(ctl:reset("ward") and ctl:remaining("ward") == 0)
end)

test("skill passive dispatch is ordered, event-only, recursion-safe and detached with entity", function()
    local order, ctl = {}, nil
    local function hit(inst, data)
        order[#order + 1] = data
        inst:emit("hit", "nested")
    end
    local control, inst, world, adapter = fixture(
        {id="one", event="hit", cooldown=4, cast=hit},
        {id="two", event="hit", cooldown=2, cast=function(_, data) order[#order + 1] = data end},
        {id="three", event="hungerdelta", cast=function() error("cost echo") end},
        {id="attack", cost={hunger=1}, cast=function(who)
            local ok, why = ctl:cast("attack")
            assert(not ok and why == "busy")
            who:emit("hit", "initial")
        end}
    )
    ctl = control
    assert(adapter:attach(inst) == ctl)
    local ok, why = ctl:cast("one")
    assert(not ok and why == "passive")
    assert(ctl:cast("attack") and table.concat(order, ",") == "initial,nested")
    world.time = 2
    inst:emit("hit", "again")
    assert(table.concat(order, ",") == "initial,nested,again")
    inst:emit("onremove")
    assert(not next(inst.events))
end)

test("skill snapshot restores cooldown and enabled state without copying events or runtime references", function()
    local ctl, _, world, adapter = fixture(
        {id="saved", cast=function() end, enabled=false, cooldown=10},
        {id="temp", cast=function() end, persist=false, cooldown=8},
        {id="other", cast=function() end}
    )
    assert(not ctl:cast("saved") and ctl:set_enabled("saved", true) and ctl:cast("saved"))
    assert(ctl:set_enabled("other", false) and ctl:cast("temp"))
    world.time = 4
    local data = ctl:save()
    assert(data.saved.remaining == 6 and not data.temp and data.other.enabled == false)
    world.time = 400
    data.unknown = {remaining=10}
    local second = adapter:attach(actor())
    assert(second:load(data) and second:remaining("saved") == 6 and ctl:remaining("saved") == 0)
    assert(not second:can_cast("other") and second:can_cast("temp"))
    data.saved.remaining = -1
    test.raises("remaining", function() second:load(data) end)
    assert(second:remaining("saved") == 6)
    world.time = 406
    assert(second:can_cast("saved"))
    assert(second:load({}) and not second:can_cast("saved") and second:can_cast("other"))
end)

test("skill rejected or errored callbacks release locks without enabling free retries", function()
    local ctl, inst = fixture({
        id="error", cost={ hunger=1 }, cooldown=4, cast=function() error("cast failed") end,
    })
    local c = inst.components.hunger
    local spend = c.DoDelta
    inst.components.hunger = nil
    assert(not ctl:cast("error"))
    inst.components.hunger = c
    c.DoDelta = function() end
    assert(not ctl:cast("error") and ctl:remaining("error") == 0)
    c.DoDelta = function() error("pay failed") end
    test.raises("pay failed", function() ctl:cast("error") end)
    c.DoDelta = spend
    test.raises("cast failed", function() ctl:cast("error") end)
    assert(c.current == 9 and ctl:remaining("error") == 4)
    assert(not ctl:cast("error") and ctl:reset("error") and ctl:can_cast("error"))
end)
