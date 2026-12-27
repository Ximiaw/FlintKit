-- 将声明编译为原生状态、事件和动作处理器，所有写入均延迟到注册阶段。
local check = require("mdst.check")
local methods = require("mdst.methods")
local M = {}

local function list(items, label)
    if items == nil then return {} end
    return check.list(items, label)
end

local function unique(values, label)
    if values == nil then return end
    local seen = {}
    for _, value in ipairs(check.list(values, label)) do
        check.string(value, label)
        assert(not seen[value], "duplicate " .. label .. " " .. value)
        seen[value] = true
    end
    return values
end

local function events(ctx, entries, graph)
    local seen, result = {}, {}
    for i, entry in ipairs(list(entries, "events")) do
        check.type(entry, "table", "event")
        local name = check.string(entry.name, "event.name"):lower()
        local fn = check.type(entry.fn, "function", "event.fn")
        if graph then ctx:claim("stategraph event", graph .. "/" .. name) end
        assert(not seen[name], "duplicate state event " .. name)
        seen[name] = true
        result[i] = ctx:api("EventHandler")(name, fn)
    end
    return result
end

local function state(ctx, graph, entry)
    check.type(entry, "table", "state")
    local name = check.id(entry.name, "state.name")
    ctx:claim("stategraph state", graph .. "/" .. name)
    local spec = {
        name = name, tags = unique(entry.tags, "state.tags"),
        server_states = unique(entry.server_states, "state.server_states"),
        events = events(ctx, entry.events), timeline = {},
    }
    for _, key in ipairs({ "onenter", "onexit", "onupdate", "ontimeout" }) do
        if entry[key] ~= nil then spec[key] = check.type(entry[key], "function", "state." .. key) end
    end
    for _, key in ipairs({ "forward_server_states", "no_predict_fastforward" }) do
        if entry[key] ~= nil then spec[key] = check.type(entry[key], "boolean", "state." .. key) end
    end
    assert(spec.forward_server_states == nil or spec.server_states, "missing state.server_states")
    assert(not spec.server_states or spec.no_predict_fastforward == nil, "unexpected state.no_predict_fastforward")
    local seen = {}
    for i, step in ipairs(list(entry.timeline, "state.timeline")) do
        check.type(step, "table", "timeline entry")
        assert((step.frame == nil) ~= (step.time == nil), "timeline expects either frame or time")
        local time
        if step.frame ~= nil then
            local frame = check.number(step.frame, "timeline.frame", 0)
            assert(frame % 1 == 0, "timeline.frame must be an integer")
            time = check.number(ctx:need("FRAMES"), "FRAMES", 0) * frame
        else
            time = step.time
        end
        check.number(time, "timeline.time", 0)
        -- 原生 State 会按时间做不稳定排序，同一时刻的操作请合并在回调中。
        assert(not seen[time], "duplicate timeline time")
        seen[time] = true
        spec.timeline[i] = ctx:api("TimeEvent")(time, check.type(step.fn, "function", "timeline.fn"))
    end
    return ctx:api("State")(spec)
end

-- action.graphs 与 stategraph.handlers 共享重名检查。动作对象要在 AddAction 后才能取得。
function M.handler(ctx, graph, id, dest, condition)
    local code = check.id(check.string(id, "handler.action"):lower(), "handler.action"):upper()
    local actions = check.type(ctx:need("ACTIONS"), "table", "ACTIONS")
    assert(actions[code] or (ctx.claimed.action and ctx.claimed.action[code]), "unknown action " .. code)
    if type(dest) ~= "function" then check.string(dest, "handler.state") end
    if condition ~= nil then check.type(condition, "function", "handler.condition") end
    ctx:claim("stategraph handler", graph .. "/" .. code)
    local add, make = ctx:api("AddStategraphActionHandler"), ctx:api("ActionHandler")
    return function()
        add(graph, make(assert(actions[code], "unregistered action " .. code), dest, condition))
    end
end

local function prepare(ctx, c)
    local graph = check.string(c.graph, "stategraph.graph")
    local states, handlers = {}, {}
    for i, entry in ipairs(list(c.states, "stategraph.states")) do
        states[i] = state(ctx, graph, entry)
    end
    local graph_events = events(ctx, c.events, graph)
    for i, entry in ipairs(list(c.handlers, "stategraph.handlers")) do
        check.type(entry, "table", "handler")
        handlers[i] = M.handler(ctx, graph, entry.action, entry.state, entry.condition)
    end
    assert(#states + #graph_events + #handlers > 0, "empty stategraph declaration")
    local add_state = #states > 0 and ctx:api("AddStategraphState")
    local add_event = #graph_events > 0 and ctx:api("AddStategraphEvent")
    return function()
        for _, value in ipairs(states) do add_state(graph, value) end
        for _, value in ipairs(graph_events) do add_event(graph, value) end
        for _, install in ipairs(handlers) do install() end
    end
end

function M.adapter()
    return {
        methods = methods("graph states events handlers",
            { state = "states", event = "events", handler = "handlers" }),
        prepare = prepare,
    }
end

return M
