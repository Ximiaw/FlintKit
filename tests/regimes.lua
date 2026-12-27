local test = require("tests.test")
local Regimes = require("mdst.regimes")
local mdst = require("mdst")

local function fixture(definitions)
    local world = { events = {}, ticks = 0 }
    function world:PushEvent(name, data)
        assert(name == "fk_regime_changed")
        self.events[#self.events + 1] = data
    end
    function world:DoPeriodicTask(dt, fn)
        assert(dt == 1)
        self.ticks = self.ticks + 1
        self.task = fn
        return { Cancel = function() self.task = nil end }
    end
    local c = Regimes.controller(world)
    c:Configure(definitions, function() return { "player" } end)
    return world, c
end

test("regimes: delayed load, isolated worlds, transition order and cleanup", function()
    local rules = Regimes.adapter()
    local app = mdst.new({}):use("regimes", rules)
    app:add("regimes", {
        id = "one",
        enter = function(w, s, resume)
            assert(w.fk_regime == "one" and s == w.fk_regime_state)
            if resume then assert(s.count == 1) else s.count = 0 end
        end,
        tick = function(_, s, players)
            assert(players[1] == "player")
            s.count = s.count + 1
        end,
        leave = function(w, s)
            assert(w.fk_regime == "one" and s.count == 2)
            w.cleaned = true
        end,
    }):add("regimes", {
        id = "two", enter = function(w, s) assert(w.cleaned and not s.count) end,
    }):prepare()
    assert(next(rules.definitions) == nil)
    app:finish()
    local w, a = fixture(rules.definitions)
    a:OnPostInit()
    assert(not a:Set("missing") and not a:Set(nil))
    assert(a:Set("one") and not a:Set("one"))
    w.task()
    local saved = a:OnSave()
    assert(saved.id == "one" and saved.state.count == 1)
    local world, b = fixture(rules.definitions)
    b:OnLoad(saved)
    assert(b:OnSave() == saved and not world.fk_regime)
    b:OnPostInit()
    b:OnPostInit()
    assert(world.ticks == 1 and world.events[1].resuming)
    world.task()
    assert(b:Set("two") and w.fk_regime == "one")
    assert(b:Set(nil) and b:OnSave() == nil)
    b:OnRemoveFromEntity()
    assert(not world.task)
end)

test("regimes: invalid declaration never partially installs rules", function()
    for _, bad in ipairs({ {id="ok"}, {id="bad", tick=false} }) do
        local adapter = Regimes.adapter()
        local app = mdst.new({}):use("regimes", adapter)
        app:add("regimes", { id="ok" }):add("regimes", bad)
        test.raises("prepare regimes[2]", function() app:finish() end)
        assert(not next(adapter.definitions))
    end
end)

test("placers: missing prefab file prevents construction", function()
    local env = { MakePlacer = function() error("unexpected placer") end }
    local app = mdst.new(env):use("placers", require("mdst.placers"), 42)
    app:add("placers", { name = "one", bank = "test", build = "test", animation = "idle" })
    test.raises("prefab_file", function() app:finish() end)
    assert(not env.PrefabFiles)
end)

test("placers: name collisions with prefabs fail before engine registration", function()
    local app = mdst.new({
        Prefab = function() error("unexpected prefab") end,
        MakePlacer = function() error("unexpected placer") end,
    }):prefab_file("duplicate_test"):use("placers", require("mdst.placers"), 42)
    app:add("prefabs", { prefab_name = "one", factory = print }):add("placers", { name = "one" })
    test.raises("duplicate prefab one", function() app:finish() end)
end)
