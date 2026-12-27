local test = require("tests.test")
local mdst = require("mdst")
local check = require("mdst.check")

local audit = {
    methods = {
        set_id = function(self, id)
            self.config.id = id
            return self
        end,
    },
    prepare = function(ctx, c)
        ctx:claim("event", check.id(c.id, "id"))
        local log = ctx:need("log")
        return function()
            log[#log + 1] = c.id .. ctx.args.suffix
        end
    end,
}

test("independent instances, stable priority order and idempotent finish", function()
    local a, b = { log = {} }, { log = {} }
    local app = mdst.new(a):use("last", audit):use("first", audit, 1)
    local other = mdst.new(b):use("last", audit)
    local template = { id = "a" }
    local builder = app:module("last"):new(template):set_id("b")
    builder:new(template):finish():add("first", { id = "c" })
    assert(template.id == "a")
    template.id = "changed"
    other:add("last", { id = "b" }):args({ suffix = "!" }):finish()
    app:args():args({ suffix = "+" }):prepare()
    assert(#a.log == 0 and b.log[1] == "b!")
    test.raises("ready", function() builder:set_id("late") end)
    app:finish():finish()
    assert(table.concat(a.log) == "c+b+a+" and app.state == "finished")
    test.raises("finished", function() app:args() end)
    test.raises("finished", function() builder:new() end)
end)

test("interleaved builders publish separate prefab files", function()
    local function prefab(id) return id end
    local a = mdst.new({ Prefab = prefab }):prefab_file("sample_first")
    local b = mdst.new({ Prefab = prefab }):prefab_file("sample_second")
    local open = a:prefabs():new({ factory = print }):set_prefab_name("sample")
    b:prefabs():new({ factory = print }):set_prefab_name("other"):finish():finish()
    open:finish():finish()
    assert(mdst.export("sample_first") == "sample")
    assert(mdst.export("sample_second") == "other")
end)

test("prefab declarations require a file before registration", function()
    local calls = 0
    local env = { STRINGS = {}, Prefab = function() calls = calls + 1 end }
    local app = mdst.new(env):add("prefabs", { prefab_name = "one", name = "One", factory = print })
    test.raises("prefab_file", function() app:finish() end)
    assert(calls == 0 and not env.PrefabFiles and not next(env.STRINGS))
end)

test("preflight failure identifies original index and prevents partial registration", function()
    local env = { log = {}, STRINGS = {} }
    local app = mdst.new(env):use("audit", audit)
    app:add("audit", { id = "same" }):add("audit", { id = "same" })
    app:add("strings", { path = { "NAMES", "TEST" }, text = "name" })
    test.raises("prepare audit[2]", function() app:finish() end)
    assert(not next(env.STRINGS) and #env.log == 0)
    test.raises("failed", function() app:finish() end)
end)

test("a failed or reentrant registration cannot be replayed", function()
    local app = mdst.new({})
    local calls = 0
    app:use("bad", { prepare = function()
        return function()
            calls = calls + 1
            app:finish()
        end
    end }):add("bad", {})
    test.raises("register bad[1]", function() app:finish() end)
    test.raises("failed", function() app:finish() end)
    assert(calls == 1)
end)

test("invalid plugin declarations fail early", function()
    local app = mdst.new({}):use("audit", audit)
    test.raises("duplicate module", function() app:use("recipes", audit) end)
    test.raises("duplicate module", function() app:use("audit", audit) end)
    test.raises("unknown module", function() app:module("typo") end)
    test.raises("adapter.prepare", function() app:use("invalid", {}) end)
    test.raises("call :new()", function() app:module("audit"):set_id("id") end)
    test.raises("prepare result", function()
        app:use("invalid", { prepare = function() end }):add("invalid"):finish()
    end)
end)

test("strict globals, false values and missing optional APIs", function()
    local strict = { setting = true, log = {} }
    setmetatable(strict, { __index = function() error("undeclared global") end })
    local app = mdst.new({ GLOBAL = strict, setting = false })
    assert(app.context:get("missing") == nil and app.context:need("setting") == false)
    test.raises("missing DST API Absent", function() app.context:need("Absent") end)
    app:use("audit", audit):args({ suffix = "" }):add("audit", { id = "ok" }):finish()
    assert(strict.log[1] == "ok")
end)

test("reserved prefab names collide across modules before registration", function()
    local calls = 0
    local app = mdst.new({
        Prefab = function() calls = calls + 1 end,
    }):prefab_file("sample_conflict")
    app:add("character", { name = "sample" }):add("prefabs", { prefab_name = "sample", factory = print })
    test.raises("duplicate prefab sample", function() app:finish() end)
    assert(calls == 0)
end)

test("bundle names are exclusive until consumed and failed bundles never publish", function()
    local env = { Prefab = function(name) return name end }
    local function bundled()
        return mdst.new(env):prefab_file("mod_bundle"):add("prefabs", { prefab_name = "one", factory = print })
    end
    local app = bundled():use("broken", { prepare = function()
        return function() error("failed adapter") end
    end }):add("broken")
    test.raises("failed adapter", function() app:finish() end)
    assert(env.PrefabFiles == nil)
    test.raises("no pending", function() mdst.export("mod_bundle") end)
    bundled():finish()
    test.raises("duplicate prefab file", function() bundled():finish() end)
    test.raises("pending prefab file", function() mdst.new({}):prefab_file("mod_bundle"):prepare() end)
    assert(mdst.export("mod_bundle") == "one")
    test.raises("no pending", function() mdst.export("mod_bundle") end)
    local empty = {}
    mdst.new(empty):prefab_file("empty"):finish()
    assert(not empty.PrefabFiles)
end)

test("reject malformed environment lists, identifiers and nonfinite values", function()
    test.raises("dense array", function() mdst.new({ Assets = { [2] = {} } }):finish() end)
    test.raises("array", function() check.list({ label = true }, "tags") end)
    test.raises("prefab file", function() mdst.new({}):prefab_file("../file") end)
    for _, n in ipairs({ 0/0, math.huge, -math.huge }) do
        test.raises("finite", function() check.number(n, "num") end)
    end
end)
