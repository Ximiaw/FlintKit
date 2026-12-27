local test = require("tests.test")
local mdst = require("mdst")
local Network = require("mdst.network")

local function entity(guid)
    local inst = { GUID = guid, Network = { GetNetworkID = function() return guid end }, callbacks = {} }
    function inst:IsValid() return not self.removed end
    function inst:ListenForEvent(event, fn)
        self.callbacks[event] = self.callbacks[event] or {}
        table.insert(self.callbacks[event], fn)
    end
    function inst:RemoveEventCallback(event, fn)
        local list = self.callbacks[event]
        for i, handler in ipairs(list) do
            if fn == handler then table.remove(list, i) break end
        end
        if #list == 0 then self.callbacks[event] = nil end
    end
    function inst:PushEvent(event)
        local calls = {}
        for i, fn in ipairs(self.callbacks[event] or {}) do calls[i] = fn end
        for _, fn in ipairs(calls) do fn(self) end
    end
    return inst
end

local function host(server)
    local env = { modname = "garden", TheWorld = { ismastersim = server }, vars = {}, writes = {} }
    local function constructor(kind)
        return function(guid, path, dirty)
            assert((kind == "event") == (dirty == nil))
            local var = { guid = guid, name = path, dirty = dirty or path, kind = kind }
            if kind == "bool" then var.data = false end
            function var:value() return self.data end
            function var:set(value)
                assert(env.TheWorld.ismastersim and self.kind ~= "event")
                env.writes[#env.writes + 1] = self.name
                self.data = value
            end
            function var:push()
                assert(env.TheWorld.ismastersim and self.kind == "event")
                self.count = (self.count or 0) + 1
            end
            env.vars[#env.vars + 1] = var
            return var
        end
    end
    for _, kind in ipairs({
        "bool", "tinybyte", "smallbyte", "byte", "shortint", "ushortint", "int", "uint", "float",
        "entity", "hash", "string", "bytearray", "smallbytearray", "ushortarray",
    }) do env["net_" .. kind] = constructor(kind) end
    env.net_event = setmetatable({}, {
        __call = function(_, ...) return constructor("event")(...) end,
    })
    local net = Network.adapter()
    return mdst.new(env):use("network", net, 25), net, env
end

local function setup(server)
    local app, net, env = host(server)
    local fields = {
        { name = "power", type = "byte", default = 42 },
        { name = "active", type = "bool", default = false },
        { name = "burst", type = "event" },
    }
    app:add("network", { id = "skill", fields = fields }):finish()
    local inst = entity(123)
    return net, inst, env, net:attach(inst, "skill")
end

test("network preflight rejects malformed schemas before any engine allocation", function()
    local flag = { name = "enabled", type = "bool" }
    for _, fields in ipairs({
        {}, { [2] = flag }, { flag, flag }, { { name = "not-valid", type = "bool" } },
        { { name = "count", type = "byte", default = 256 } }, { { name = "count", type = "bogus" } },
        { { name = "count", type = "event", default = false } },
        { { name = "friend", type = "entity", default = entity(4) } },
    }) do
        local app, net, env = host(true)
        app:add("network", { id = "first", fields = { flag } })
        app:add("network", { id = "second", fields = fields })
        test.raises("prepare network[2]", function() app:finish() end)
        test.raises("unknown network schema", function() net:attach(entity(1), "first") end)
        assert(#env.vars == 0)
    end
    local app, _, env = host(true)
    app:add("network", { id = "test", fields = { flag } }):add("network", { id = "test", fields = { flag } })
    test.raises("duplicate network", function() app:finish() end)
    assert(#env.vars == 0)
    app, _, env = host(false)
    env.net_bool = nil
    app:add("network", { id = "flags", fields = { flag } })
    test.raises("missing DST API net_bool", function() app:finish() end)
end)

test("network creates identical ordered layouts, server defaults and client write guards", function()
    local net, inst, env, server = setup(true)
    local _, _, replica, client = setup(false)
    assert(#env.vars == 3 and #replica.vars == 3)
    assert(#env.writes == 2 and #replica.writes == 0)
    assert(env.vars[1].name == "mdst.garden.skill.power")
    for i, var in ipairs(env.vars) do
        local peer = replica.vars[i]
        assert(var.guid == 123 and var.kind == peer.kind and var.name == peer.name and var.dirty == peer.dirty)
    end
    assert(server:get("power") == 42 and server:get("active") == false)
    assert(net:find(inst, "skill") == server and net:attach(inst, "skill") == server and #env.vars == 3)
    local ok, reason = client:set("power", 99)
    assert(not ok and reason == "not_master" and not client:update({ active = true }) and not client:push("burst"))
    assert(#replica.writes == 0)
end)

test("network validates updates before writing and propagates dirty events, including false", function()
    local _, _, env, server = setup(true)
    local _, inst, replica, client = setup(false)
    local seen = {}
    local stop = client:watch("active", function(source, value, old)
        assert(source == inst)
        seen[#seen + 1] = { value, old }
    end, true)
    test.raises("<= 255", function() server:update({ active = true, power = 256 }) end)
    test.raises("unknown network field", function() server:update({ active = true, fake = 1 }) end)
    assert(#env.writes == 2 and server:get("active") == false)
    for _, value in ipairs({ true, false }) do
        assert(server:update({ active = value, power = 7 }))
        assert(env.writes[#env.writes - 1] == env.vars[1].name and env.writes[#env.writes] == env.vars[2].name)
        replica.vars[2].data = env.vars[2].data
        inst:PushEvent(env.vars[2].dirty)
    end
    assert(#seen == 3 and seen[1][1] == false and seen[1][2] == nil)
    assert(seen[2][1] and seen[2][2] == false and seen[3][1] == false and seen[3][2])
    assert(stop() and not stop())
    inst:PushEvent(env.vars[2].dirty)
    assert(#seen == 3 and server:snapshot().active == false)
end)

test("network event pulses have no readable state, and removal cancels pending listeners", function()
    local net, inst, env, state = setup(true)
    local count = 0
    state:watch("burst", function(target)
        assert(target == inst)
        count = count + 1
    end)
    assert(state:push("burst") and env.vars[3].count == 1 and state:snapshot().burst == nil)
    inst:PushEvent(env.vars[3].dirty)
    assert(count == 1)
    test.raises("cannot be read immediately", function() state:watch("burst", print, true) end)
    test.raises("no value", function() state:get("burst") end)
    test.raises("use push", function() state:set("burst", true) end)
    test.raises("expects an event", function() state:push("power") end)
    state:watch("power", function() inst:PushEvent("onremove") end)
    state:watch("power", function() error("called after detach") end)
    inst:PushEvent(env.vars[1].dirty)
    assert(not next(inst.callbacks) and not net:find(inst, "skill"))
    local ok, reason = state:set("power", 1)
    assert(not ok and reason == "inactive" and not state:update({ power = 3 }) and not state:push("burst"))
    test.raises("detached", function() state:get("power") end)
    inst.removed = true
    test.raises("live networked", function() net:attach(inst, "skill") end)
end)

test("network reuses netvars on reattach and protects paths across independent adapters", function()
    local net, inst, env, state = setup(true)
    test.raises("callback failed", function()
        state:watch("power", function() error("callback failed") end, true)
    end)
    assert(not inst.callbacks[env.vars[1].dirty])
    assert(state:set("power", 12) and state:detach() and not state:detach())
    local fresh = net:attach(inst, "skill")
    assert(fresh ~= state and fresh:get("power") == 12 and #env.vars == 3)
    local other = setup(true)
    test.raises("duplicate network schema", function() other:attach(inst, "skill") end)
    local app, namespaced, alt = host(true)
    app:add("network", { id = "skill", namespace = "second", fields = {
        { name = "power", type = "shortint", default = -12 },
    } }):finish()
    assert(namespaced:attach(inst, "skill"):get("power") == -12)
    assert(alt.vars[1].name == "mdst.second.skill.power")
    local dummy = entity(30)
    dummy.Network = nil
    test.raises("live networked", function() net:attach(dummy, "skill") end)
end)

test("network scalar types enforce signed, unsigned, precision and entity constraints", function()
    local app, net = host(true)
    local fields = {}
    for _, kind in ipairs({
        "tinybyte", "smallbyte", "shortint", "ushortint", "int", "uint", "float", "hash", "string", "entity",
    }) do fields[#fields + 1] = { name = kind, type = kind } end
    app:add("network", { id = "numbers", fields = fields }):finish()
    local state = net:attach(entity(2), "numbers")
    assert(state:update({
        tinybyte = 7, smallbyte = 63, shortint = -32767, ushortint = 65535, int = -2147483647, uint = 4294967295,
        float = 1.25, hash = "redgem", string = "", entity = entity(3),
    }))
    for _, pair in ipairs({
        { "tinybyte", -1 }, { "smallbyte", 64 }, { "shortint", -32768 }, { "ushortint", 1.5 },
        { "int", -2147483648 }, { "uint", 4294967296 }, { "float", 0/0 }, { "float", 1e40 },
        { "string", "abc\0def" }, { "hash", true }, { "entity", {} },
    }) do
        test.raises("mdst.garden.numbers", function() state:set(pair[1], pair[2]) end)
    end
    assert(state:get("entity").GUID == 3 and state:set("entity", nil) and state:get("entity") == nil)
end)

test("network arrays reject holes and clip neither out-of-range values nor length", function()
    local app, net = host(true)
    local values = { 0, 255 }
    local fields = {
        { name = "bytes", type = "bytearray", default = values },
        { name = "small", type = "smallbytearray" },
        { name = "long", type = "ushortarray" },
    }
    app:add("network", { id = "arrays", fields = fields }):prepare()
    values[2], fields[1].type = 2, "int"
    app:finish()
    local state = net:attach(entity(1), "arrays")
    local snapshot = state:snapshot()
    snapshot.bytes[2] = 100
    assert(state:get("bytes")[2] == 255)
    values[2] = 63
    state:set("small", values)
    values[2] = 200
    assert(state:get("small")[2] == 63)
    test.raises("<= 63", function() state:set("small", values) end)
    test.raises("dense", function() state:set("long", { [2] = 0 }) end)
    for i = 1, 31 do values[i] = 65535 end
    assert(state:set("long", values))
    values[32] = 42
    test.raises("exceeds 31", function() state:set("long", values) end)
end)


test("network rejects unresolved entity references without writing earlier fields", function()
    local app, net, env = host(true)
    app:add("network", { id = "target", fields = {
        { name = "visible", type = "bool" }, { name = "focus", type = "entity" },
    } }):finish()
    local state = net:attach(entity(1), "target")
    local pending, removed = entity(-1), entity(2)
    removed.removed = true
    test.raises("registered network ID", function() state:update({ visible = true, focus = pending }) end)
    test.raises("live networked entity", function() state:set("focus", removed) end)
    assert(#env.writes == 0 and not state:get("visible"))
    pending.Network.GetNetworkID = function() return 29762 end
    assert(state:set("focus", pending) and state:get("focus") == pending)
end)
