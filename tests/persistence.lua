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
