local test, entity = require("tests.test"), require("tests.entity").new
local mdst = require("mdst")
local install = require("mdst.gameplay")
local function setup(server)
    local env = { TheWorld = { ismastersim = server ~= false }, STRINGS = {} }
    local app = mdst.new(env)
    return app, install(app, { "dialogue", "party" }), env
end

local function timer(p)
    local jobs = {}
    p.DoTaskInTime = function(_, delay, fn)
        local task = { delay = delay, fire = fn, Cancel = function(t) t.cancelled = true end }
        jobs[#jobs + 1] = task
        return task
    end
    return jobs
end

test("gameplay installer and dialogue graph reject invalid input before registration", function()
    local app, _, env = setup()
    test.raises("unknown gameplay", function() install(app, { "event", "bad" }) end)
    assert(not app.adapters.event)
    test.raises("duplicate module", function() install(app, { "party" }) end)
    app:add("strings", { path = { "TEST" }, text = "bad" })
    app:dialogue():new():set_id("chat"):set_start("a")
        :add_node("a", { text = "hi", options = { { label = "go", next = "b" } } })
    test.raises("unknown next", function() app:finish() end)
    assert(not env.STRINGS.TEST)
    local broken = setup()
    broken:add("party", { id = "a", limit = 2.5 })
    test.raises("integer", function() broken:prepare() end)
end)

local function chat(server)
    local app, kit = setup(server)
    local d, log = kit.dialogue, {}
    local function reward(p)
        assert(not d:choose(p, d:view(p).revision, 1))
        p.count = (p.count or 0) + 1
        if p.broken then error("broken reward") end
        return not p.rejected
    end
    app:add("dialogue", {
        id = "chat", start = "a", range = 4, timeout = 10,
        guard = function(p) return not p.denied end,
        on_change = function(_, _, reason) log[#log + 1] = reason end,
        nodes = {
            a = { text = "hi", options = {
                { label = "buy", next = "b", when = function(p) return not p.poor end, run = reward },
                { label = "bye" },
            } },
            b = { text = function() return "ok" end, options = { { label = function() return "bye" end } } },
        },
    }):finish()
    return d, log
end

test("dialogue choices bind to player, target, revision and the current eligibility", function()
    local d, log = chat()
    local a, b, npc = entity(), entity(), entity()
    local jobs = timer(a)
    assert(d:open("chat", a, npc) and not d:open("chat", a, npc))
    local v = d:view(a)
    v.options[1] = "changed"
    assert(d:view(a).options[1] == "buy" and not d:choose(a, v.revision, 0))
    assert(d:open("chat", b, npc) and not d:choose(b, v.revision, 1))
    a.poor = true
    assert(not d:choose(a, v.revision, 1) and not a.count)
    assert(d:view(a).options[1] == "bye" and jobs[1].cancelled)
    jobs[1].fire()
    assert(d:choose(a, d:view(a).revision, 1) and not d:view(a))
    local rev = d:view(b).revision
    assert(d:choose(b, rev, 1) and b.count == 1 and not d:choose(b, rev, 1))
    assert(d:view(b).text == "ok")
    npc:Remove()
    assert(log[#log] == "removed" and not d:view(b))
end)

test("dialogue rejects remote, expired, out of range and failed callbacks", function()
    local d, log = chat()
    local p, npc = entity(), entity()
    local jobs = timer(p)
    assert(not chat(false):open("chat", p, npc))
    assert(not d:open("chat", p))
    assert(d:open("chat", p, npc))
    jobs[1].fire()
    assert(log[#log] == "timeout" and not d:view(p))
    assert(d:open("chat", p, npc))
    p.rejected = true
    local rev = d:view(p).revision
    assert(not d:choose(p, rev, 1) and d:view(p).revision ~= rev)
    p.broken = true
    test.raises("broken reward", function() d:choose(p, d:view(p).revision, 1) end)
    assert(not d:view(p))
    assert(d:open("chat", p, npc))
    p.GetDistanceSqToInst = function() return 17 end
    assert(not d:choose(p, d:view(p).revision, 1) and not d:view(p))
end)

local function party(server)
    local app, kit = setup(server)
    app:party():new():set_id("raid"):set_limit(3):set_timeout(15)
        :set_eligible(function(p) return not p.blocked end)
        :set_on_change(function(members) members[1] = nil end)
    app:finish()
    return kit.party:get("raid")
end

test("party manages simultaneous teams, leader rights, invites and disconnects", function()
    local group, a, b, c, d = party(), entity(), entity(), entity(), entity()
    assert(not party(false):create(a))
    assert(group:create(a) and group:create(d) and not group:create(a))
    assert(group:invite(a, b) and not group:invite(d, b) and not group:accept(b, d))
    assert(group:accept(b, a) and not group:accept(b, a) and not group:invite(b, c))
    assert(group:invite(a, c) and group:transfer(a, b) and not group:inviter(c))
    assert(group:leader(a) == b and not group:disband(a) and not group:kick(a, b))
    assert(group:invite(b, c) and group:accept(c, b) and not group:invite(b, entity()))
    assert(not group:kick(d, c) and group:kick(b, c))
    group:members(a)[1] = c
    assert(group:leader(a) == b)
    b:Remove()
    assert(group:leader(a) == a and group:disband(a) and not group:leader(a))
    assert(group:leader(d) == d)
end)

test("party expires invitations without cancelling a newer one", function()
    local g, a, b = party(), entity(), entity()
    local jobs = timer(b)
    assert(g:create(a) and g:invite(a, b) and jobs[1].delay == 15)
    assert(g:decline(b) and jobs[1].cancelled and g:invite(a, b))
    jobs[1].fire()
    assert(g:inviter(b) == a)
    jobs[2].fire()
    b.blocked = true
    assert(not g:inviter(b) and not g:invite(a, b))
    b.blocked = nil
    assert(g:invite(a, b))
    a:Remove()
    assert(not g:inviter(b) and not g:leader(a))
end)

test("RPC policy checks arity, numeric ranges, payloads and per-player limits before guard", function()
    local fn, calls, t = nil, 0, 10
    local app = mdst.new({
        modname = "test", GetTime = function() return t end, AddModRPCHandler = function(_, _, f) fn = f end,
    })
    app:rpc():new():set_name("test"):set_to("server"):set_interval(1)
        :add_param({ type = "integer", min = 1, max = 3 }):add_param({ type = "string", max = 4 })
        :add_param({ type = "boolean" }):set_guard(function(p) calls = calls + 1 return not p.blocked end)
        :set_fn(function(_, x) return x end)
    app:finish()
    local a, b = entity(), entity()
    for _, n in ipairs({ 0, -1, 1.1, 4, 0/0, math.huge, "1" }) do assert(not fn(a, n, "ok", false)) end
    assert(not fn(a, 1, "ok") and not fn(a, 1, "ok", 0) and not fn(a, 1, "ok", false, nil))
    assert(not fn(a, 1, "\0", false) and not fn(a, 1, "abcde", true) and not fn(nil, 2, "ok", true))
    assert(calls == 0 and fn(a, 1, "ok", false) == 1 and not fn(a, 2, "ok", false))
    assert(fn(b, 3, "yes", true) == 3 and calls == 2)
    t = 11
    b.blocked = true
    assert(not fn(b, 1, "", false) and calls == 3 and fn(a, 2, "ok", false) == 2)
end)

test("inspection sorts a detached preview and exposes failures without triggering registration", function()
    local inspect = require("mdst.inspect")
    local app, _, env = setup()
    app:add("party", { id = "team" }):add("strings", { path = { "TITLE" }, text = "hello" })
    local preview = inspect(app)
    assert(preview.order[1].index == 2 and preview.modules.party.count == 1 and not env.STRINGS.TITLE)
    preview.order[1].index = 55
    app:finish()
    local view = inspect(app)
    assert(view.state == "finished" and view.modules.strings.count == 1 and view.claims.party[1] == "team")
    view.claims.party[1] = "changed"
    assert(inspect(app).claims.party[1] == "team")
    local broken = mdst.new({ modname = "test", AddClientModRPCHandler = error })
    broken:add("rpc", { name = "test", to = "client", params = {}, fn = error })
    test.raises("require server", function() broken:finish() end)
    assert(inspect(broken).failure:find("rpc[1]", 1, true))
end)
