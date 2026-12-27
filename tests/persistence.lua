local test = require("tests.test")
local install = require("mdst.foundations")
local mdst = require("mdst")
local function entity()
    return { IsValid = function() return true end }
end

local function setup(...)
    local world = { ismastersim = true }
    local app = mdst.new({ TheWorld = world })
    local slots = install(app, {"persistence"}).persistence
    for _, c in ipairs({...}) do app:add("persistence", c) end
    app:finish()
    return slots, world
end

test("persistence: preserves original engine refs, argument order and multiple slots", function()
    local log, refs = {}, { 101, 102 }
    local slots = setup({ id = "a", defaults = { counted = 1 } }, {
        id = "b",
        save = function(inst, state) return { count = inst.count + state.bonus } end,
        load = function(inst, data, ents)
            assert(ents == refs and inst.loaded)
            inst.count = data.count
            log[#log + 1] = "b"
        end,
    })
    local inst = entity()
    function inst:OnSave(data, flag)
        assert(flag)
        data.existing = self.count
        return refs, nil, 5
    end
    function inst:OnLoad(data, ents, flag)
        assert(data.existing == 4 and ents == refs and flag)
        self.loaded = true
        log[#log + 1] = "base"
        return nil, 3
    end
    inst.count = 4
    local a = slots:attach(inst, "a")
    assert(a == slots:attach(inst, "a"))
    local b = slots:attach(inst, "b")
    b.data.bonus = 2
    local data = {}
    local first, second, third = inst:OnSave(data, true)
    assert(first == refs and second == nil and third == 5)
    a.data.counted = 9
    local x, y = inst:OnLoad(data, refs, true)
    assert(not x and y == 3 and a.data.counted == 1 and inst.count == 6)
    assert(table.concat(log) == "baseb")
    test.raises("collision", function() inst:OnSave(data, true) end)
end)

test("persistence: two migrations are ordered, isolated and never repeated on current data", function()
    local slots = setup({
        id = "rank", version = 3,
        migrations = {
            [1] = function(d) d.score = d.score + 2 return d end,
            [2] = function(d) return { xp = d.score * 5 } end,
        },
        validate = function(d) return type(d.xp) == "number" end,
    })
    local s = slots:attach(entity(), "rank")
    local old = { version = 1, data = { score = 2 } }
    assert(s:load(old) and old.data.score == 2 and s.data.xp == 20)
    local current = s:save()
    assert(current.version == 3 and s:load(current) and s.data.xp == 20)
    s.data.xp = 50
    assert(current.data.xp == 20)
end)

test("persistence: invalid data and unknown versions survive resave without downgrade", function()
    local errors = {}
    local store = setup({
        id = "progress", version = 3, validate = function(d) return d.valid end,
        migrations = { [1] = function() error("conversion") end },
        on_error = function(_, msg) errors[#errors+1] = msg end,
    })
    local s = store:attach(entity(), "progress")
    for _, version in ipairs({ 0, 1, 2, 3, 4 }) do
        local record = { version = version, data = {} }
        assert(not s:load(record) and s.blocked and s:save() == record)
        test.raises("unreadable", function() s:player("one") end)
    end
    assert(#errors == 5 and s:load({ version = 3, data = {valid = true} }) and not s.blocked)
end)

test("persistence: separate worlds, stable user keys, nested defaults and no client writes", function()
    local original = { settings = { flag = false } }
    local store, world = setup({ id = "progress", defaults = original })
    local inst = entity()
    world.ismastersim = false
    assert(not store:attach(inst, "progress") and not inst.OnLoad and not inst.OnSave)
    world.ismastersim = true
    local one = store:attach(inst, "progress")
    one:player("a").gold = 9
    one.data.settings.flag = true
    local two = store:attach(entity(), "progress")
    assert(not original.settings.flag and not two.data.settings.flag and not two:player("a").gold)
    assert(two:load(one:save()) and two:player("a").gold == 9 and not two:player("b").gold)
    two:player("a").gold = 1
    assert(one:player("a").gold == 9)
    test.raises("userid", function() one:player("") end)
end)

test("persistence: rejects cycles, nonfinite numbers, engine objects and invalid definitions", function()
    local store = setup({ id = "a" })
    local s = store:attach(entity(), "a")
    for _, bad in ipairs({s.data, math.huge, 0/0, setmetatable({}, {}), function() end, {[false]=0}}) do
        s.data.bad = bad
        test.raises("data", function() s:save() end)
    end
    for _, bad in ipairs({{id="a"}, {id="b",version=1.5}, {id="b",save=false}, {id="b",migrations={[1]=true}}}) do
        local app = mdst.new({})
        local slots = install(app, {"persistence"}).persistence
        app:add("persistence", {id="a"}):add("persistence", bad)
        test.raises("prepare persistence", function() app:finish() end)
        test.raises("unknown persistence", function() slots:attach(entity(), "a") end)
    end
end)

test("persistence: protected load preserves unreadable records and allows recovery", function()
    local function apply(_, data) assert(data.valid, "damaged gear") end
    local seen
    local slots = setup({ id = "guarded", protect_load = true, load = apply,
        on_error = function(_, err) seen = err end }, { id = "legacy", load = apply })
    local p = entity()
    local s = slots:attach(p, "guarded")
    local bad = { version = 1, data = { valid = false } }
    assert(not s:load(bad) and s.blocked and s:save() == bad and seen:find("damaged gear"))
    assert(s:load({ version = 1, data = { valid = true } }) and not s.blocked and s:save().data.valid)
    test.raises("damaged gear", function() slots:attach(p, "legacy"):load(bad) end)
    test.raises("protect_load", function() setup({ id = "bad", protect_load = 1 }) end)
end)

test("persistence: a rejected controller leaves all fields, tasks and callbacks untouched", function()
    local mock = require("tests.entity")
    local app = mdst.new({ TheWorld = { ismastersim = true }, GetTime = function() return 1 end })
    local base = install(app, { "persistence", "buff", "combat", "boss" })
    local adventure = require("mdst.adventure")(app, { "economy", "quest" })
    local gameplay = require("mdst.gameplay")(app, { "attribute" })
    local keys = { "shop", "power", "buffs", "defense", "boss", "quest" }
    local store, seen, warnings = base.persistence, {}, {}
    local inst, owner = mock.new(), { wins = 0 }
    inst:AddComponent("health")
    local function observe()
        seen[#seen + 1] = { owner.shop:balance(), owner.buffs:stacks("ward"), owner.defense:shield(),
            owner.quest:completed(), owner.wins, owner.power:get(), owner.boss.elapsed }
    end
    app:add("economy", { id = "shop", goods = { { id = "amber", buy = 1 } } })
    app:add("quest", { id = "test", objectives = { { id = "light" } } })
    app:add("buff", { id = "ward", max_stacks = 4, duration = 10, on_change = observe })
    app:add("combat", { id = "hit", damage = 10 })
    app:add("boss", {
        id = "queen", auto_target = true, skills = { hit = mock.noop },
        phases = { { at = 1, interval = 3, skills = { "hit" } } },
    })
    app:add("attribute", { id = "power", base = 2, on_change = observe })
    app:add("persistence", {
        id = "profile", protect_load = true,
        load = function(_, data)
            local ok, warning = store:load_group(owner, keys, data, { "wins" })
            assert(ok and not warning)
        end,
        on_error = function(_, why) warnings[#warnings + 1] = why end,
    })
    app:finish()
    local tasks = {}
    local function task(_, _, fn)
        local t = { fn = fn, Cancel = function(self) self.removed = true end }
        tasks[#tasks + 1] = t
        return t
    end
    inst.DoTaskInTime, inst.DoPeriodicTask = task, task
    owner.shop, owner.quest = adventure.economy:attach(inst, "shop"), adventure.quest:attach(inst, "test")
    owner.buffs, owner.defense = base.buff:attach(inst), base.combat:attach(inst)
    owner.power, owner.boss = gameplay.attribute:attach(inst, "power"), base.boss:attach(inst, "queen")
    assert(owner.buffs:apply("ward") and #tasks == 2)
    seen = {}
    local slot = store:attach(inst, "profile")
    local previous = slot.data
    local data = { wins = 5 }
    for _, key in ipairs(keys) do data[key] = owner[key]:save() end
    data.shop.coins, data.buffs.ward.stacks, data.defense.shield = 8, 3, 12
    data.power.base, data.boss.elapsed, data.quest = 4, 9, {}
    local record = { version = 1, data = data }
    assert(not slot:load(record) and slot:save() == record and slot.data == previous)
    assert(slot.blocked and warnings[1]:find("quest", 1, true) and #seen == 0)
    assert(owner.shop:balance() == 0 and owner.wins == 0 and owner.power:get() == 2)
    assert(owner.buffs:stacks("ward") == 1 and owner.defense:shield() == 0 and owner.boss.elapsed == 0)
    assert(#tasks == 2 and not tasks[1].removed and not tasks[2].removed)
    data.quest = { completed = 1, active = false, counts = {} }
    assert(slot:load(record) and not slot.blocked and #seen == 3)
    for _, values in ipairs(seen) do assert(table.concat(values, ",") == "8,3,12,1,5,4,9") end
    assert(#tasks == 4 and tasks[1].removed and tasks[2].removed)
    tasks[2].fn()
    assert(owner.buffs:stacks("ward") == 3 and #tasks == 4)
end)

test("persistence: group preflight checks authority, keys, aliases, plan shape and rejections", function()
    local store, world = setup({ id = "saved" })
    local called = 0
    local function plan()
        called = called + 1
        return { set = { active = false }, clear = { "transient" } }
    end
    local a, b = { active = true, transient = 1, prepare_load = plan }, {}
    local state, record = { a = a, b = b, alias = a }, { a = {}, b = {}, alias = {}, wins = false }
    local function reject(reason, names, fields)
        test.raises(reason, function() store:load_group(state, names, record, fields) end)
        assert(a.active and a.transient == 1 and state.wins == nil)
    end
    world.ismastersim = false
    reject("master", { "a" })
    assert(called == 0)
    world.ismastersim = true
    reject("prepare_load", { "a", "b" })
    reject("duplicate", { "a", "a" })
    reject("duplicate", { "a", "alias" })
    reject("duplicate", { "a" }, { "a" })
    reject("missing", { "a" }, { "other" })
    b.prepare_load = function(_, d) d.forgotten = 1 return false, "busy" end
    reject("busy", { "a", "b" })
    assert(not record.b.forgotten)
    b.prepare_load = function() return { set = { value = 1 }, clear = { "value" } } end
    reject("clear", { "a", "b" })
    b.prepare_load = function() return { set = {}, notify = false } end
    reject("notify", { "a", "b" })
    b.prepare_load = function() store:load_group(state, { "a" }, record) end
    reject("recursive", { "a", "b" })
    assert(store:load_group(state, { "a" }, record, { "wins" }))
    assert(a.active == false and a.transient == nil and state.wins == false)
end)

test("persistence: preparing a plan is side-effect free and grouped values do not alias input", function()
    local store = setup({ id = "saved" })
    local mt = { __newindex = function() error("unexpected field setter") end }
    local owner = setmetatable({}, mt)
    local counter = setmetatable({ prepare_load = function(_, data) return { set = { count = data } } end }, mt)
    rawset(owner, "counter", counter)
    local record = { counter = { n = 1 }, labels = { name = "ok" } }
    assert(store:load_group(owner, { "counter" }, record, { "labels" }))
    assert(getmetatable(owner) == mt and getmetatable(counter) == mt)
    counter.count.n, owner.labels.name = 2, "changed"
    assert(record.counter.n == 1 and record.labels.name == "ok")
end)

test("persistence: post-commit notification errors do not interrupt peer notifications or undo valid data", function()
    local store = setup({ id = "saved" })
    local notified = 0
    local function plan(_, data)
        return {
            set = { n = data.n },
            notify = function()
                notified = notified + 1
                if data.n == 1 then error("observer failed") end
            end,
        }
    end
    local owner = { a = { prepare_load = plan }, b = { prepare_load = plan } }
    local ok, warning = store:load_group(owner, { "a", "b" }, { a = { n = 1 }, b = { n = 2 } })
    assert(ok and warning:find("observer failed", 1, true) and notified == 2)
    assert(owner.a.n == 1 and owner.b.n == 2)
end)
