local test = require("tests.test")
local mdst = require("mdst")
local Profession = require("mdst.profession")

local function entity()
    local inst = { events = {}, components = {} }
    function inst:IsValid() return not self.invalid end
    function inst:HasTag(tag) return self[tag] end
    function inst:ListenForEvent(name, fn)
        local handlers = self.events[name] or {}
        self.events[name] = handlers
        handlers[fn] = true
    end
    function inst:RemoveEventCallback(name, fn)
        local handlers = self.events[name]
        assert(handlers[fn])
        handlers[fn] = nil
        if not next(handlers) then self.events[name] = nil end
    end
    return inst
end

local function config()
    return {
        id="guild", start="novice", xp={10, 15, 20},
        roles={
            novice={
                base={speed=4}, growth={power=2}, skills={spark=2},
                branches={
                    mage={level=1, skill="spark", condition=function(inst) return inst.scroll, "scroll" end},
                    knight={level=3},
                },
            },
            mage={base={power=5}, growth={power=4}, skills={beam=3}},
            knight={base={armor=6}, branches={novice={level=4}}},
        },
        on_change=function(inst, career, reason, old)
            inst.reason, inst.old = reason, old
            inst.stats = career:stats()
        end,
    }
end

local function setup(c)
    local adapter, world = Profession.adapter(), { ismastersim=true }
    mdst.new({TheWorld=world}):use("profession", adapter, 27):add("profession", c or config()):finish()
    local inst = entity()
    return adapter:attach(inst, "guild"), inst, adapter, world
end

test("profession preflight validates costs, role reachability, branches and skills before registration", function()
    for _, mutate in ipairs({
        function(c) c.id = "guild" end,
        function(c) c.start = "unknown" end,
        function(c) c.roles.other = {} end,
        function(c) c.xp[1] = 0 end,
        function(c) c.xp[2] = .5 end,
        function(c) c.roles.mage.skills.beam = 5 end,
        function(c) c.roles.novice.branches.mage.skill = "beam" end,
        function(c) c.roles.knight.branches.next = {level=2} end,
        function(c) c.roles.novice.growth.power = math.huge end,
    }) do
        local a, second = Profession.adapter(), config()
        second.id = "second"
        mutate(second)
        local app = mdst.new({}):use("profession", a, 27)
        app:add("profession", config()):add("profession", second)
        test.raises("prepare profession[2]", function() app:finish() end)
        test.raises("unknown profession", function() a:attach(entity(), "guild") end)
    end
end)

test("profession multiple levels, exact boundaries, cap and attribute snapshots", function()
    local c = config()
    local ctl, p = setup(c)
    c.xp[1], c.roles.novice.base.speed = 100, 300
    assert(p.reason == "attach" and p.stats.speed == 4 and not ctl:has_skill("spark"))
    test.raises("xp", function() ctl:gain(0) end)
    test.raises("xp", function() ctl:gain(.5) end)
    assert(ctl:gain(5) and p.reason == "gain" and ctl:progress().xp == 5)
    local ok, n = ctl:gain(20)
    local info = ctl:progress()
    assert(ok and n == 2 and info.level == 3 and info.xp == 0 and info.needed == 20)
    assert(p.reason == "level" and p.old.xp == 5 and p.stats.power == 4 and ctl:has_skill("spark"))
    assert(ctl:gain(10000) and ctl:progress().level == 4 and ctl:progress().xp == 0)
    assert(not ctl:gain(1) and not ctl:progress().needed)
end)

test("profession requires a valid path, level, unlocked skill and pure condition before branching", function()
    local ctl, p = setup()
    local ok, why = ctl:can_promote("mage")
    assert(not ok and why == "skill" and not ctl:promote("knight") and not ctl:promote("unknown"))
    assert(ctl:gain(12))
    ok, why = ctl:promote("mage")
    assert(not ok and why == "scroll" and p.reason == "level")
    p.scroll = true
    assert(ctl:can_promote("mage") and ctl:promote("mage"))
    assert(p.reason == "promote" and p.old.role == "novice" and p.stats.power == 9)
    assert(ctl:progress().xp == 2 and not ctl:has_skill("spark") and not ctl:has_skill("beam"))
    assert(ctl:gain(13) and ctl:has_skill("beam") and not ctl:promote("knight"))
end)

test("profession blocks recursive mutation and restores the guard after callback failure", function()
    local c = config()
    local first = true
    c.roles.novice.branches.mage.condition = function(_, ctl)
        assert(not ctl:gain(10) and not ctl:promote("mage"))
        if first then first = false error("condition failed") end
        return true
    end
    local ctl = setup(c)
    assert(ctl:gain(10))
    test.raises("condition failed", function() ctl:promote("mage") end)
    assert(ctl:promote("mage") and ctl:progress().level == 2)
end)

test("profession syncs exactly the owned skill ids on unlock and transfer", function()
    local ctl, p = setup()
    local skill = require("mdst.skill").adapter()
    local app = mdst.new({TheWorld={ismastersim=true}, GetTime=function() return 0 end})
    app:use("skill", skill, 25)
    for _, id in ipairs({"beam", "spark", "other"}) do
        app:add("skill", {id=id, cast=function() end})
    end
    app:finish()
    local skills = skill:attach(p)
    assert(ctl:sync_skills(skills) and not skills:can_cast("spark") and skills:can_cast("other"))
    p.scroll = true
    assert(ctl:gain(25) and ctl:sync_skills(skills) and skills:can_cast("spark"))
    assert(ctl:promote("mage") and ctl:sync_skills(skills))
    assert(skills:can_cast("beam") and not skills:can_cast("spark") and skills:can_cast("other"))
end)

test("profession validates saves and restricts attachment to master", function()
    local ctl, p, adapter, world = setup()
    local second = entity()
    world.ismastersim = false
    local client, why = adapter:attach(second, "guild")
    assert(not client and why == "client" and not next(second.events) and not ctl:gain(5))
    world.ismastersim = true
    assert(ctl == adapter:attach(p, "guild") and ctl:gain(27) and ctl:promote("knight"))
    local other = adapter:attach(second, "guild")
    local data = ctl:save()
    assert(other:load(data) and second.reason == "load" and second.stats.armor == 6)
    data.level = 2
    test.raises("level", function() other:load(data) end)
    data.level, data.xp = 4, 1
    test.raises("xp", function() other:load(data) end)
    assert(other:progress().level == 3 and other:progress().xp == 2)
    next(second.events.onremove)()
    assert(not other:gain(1) and not next(second.stats) and not next(second.events))
    second.invalid = true
    assert(not adapter:attach(second, "guild"))
end)

test("expedition charges only for successful upgrades and restores earned power", function()
    local world = { TheWorld = { ismastersim = true } }
    local app = mdst.new(world)
    local kit = { equipment = require("mdst.equipment").adapter(), profession = Profession.adapter() }
    for name, mod in pairs(kit) do app:use(name, mod, 27) end
    local store = require("mdst.foundations")(app, { "persistence" }).persistence
    app:add("persistence", { id = "growth" })
    local file = "examples/expedition/scripts/fk_expedition/growth.lua"
    local growth = assert(loadfile(file))()(app, kit, world)
    app:finish()
    local p, coins = entity(), 0
    p.fk_spend = function(n)
        assert(n == 1)
        if coins < n then return false end
        coins = coins - n
        return true
    end
    growth.init(p)
    assert(p.fk_power == 0 and not growth.upgrade(p) and not growth.socket(p))
    assert(growth.equip(p) and p.fk_power == 6 and not growth.upgrade(p) and not growth.promote(p))
    coins = 10
    for _ = 1, 3 do assert(growth.upgrade(p)) end
    for _ = 1, 2 do assert(growth.socket(p)) end
    assert(not growth.upgrade(p) and not growth.socket(p) and coins == 5)
    assert(growth.train(p) and growth.train(p) and growth.promote(p) and growth.xp(p, 70))
    assert(p.fk_power == 30 and not growth.train(p))
    local data = growth.save(p)
    assert(growth.equip(p) and p.fk_power == 14)
    store:load_group({ gear = p.fk_gear, career = p.fk_career }, { "gear", "career" }, data)
    assert(p.fk_power == 30 and growth.status(p):find("满级") and coins == 5)
end)
