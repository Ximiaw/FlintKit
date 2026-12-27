-- Each mod owns its declarations. Requiring this module does not touch DST.
local Context = require("mdst.context")
local Bundle = require("mdst.bundle")
local check = require("mdst.check")

-- Load only the adapters the mod actually uses.
local builtin = {
    resources = 10, strings = 20, hooks = 30, rpc = 35, prefabs = 40,
    character = 50, filters = 60, recipes = 70, cooking = 80,
}

local App, Builder = {}, {}
App.__index = App

local function editable(app)
    assert(app.state == "open", "application is " .. app.state)
end

local function copy(config)
    local result = {}
    for k, v in pairs(config) do result[k] = v end
    return result
end

function App:args(args)
    editable(self)
    if args == nil then args = {} end
    self.context.args = check.type(args, "table", "args")
    return self
end

function App:prefab_file(file)
    editable(self)
    self.file = check.id(file, "prefab file")
    return self
end

-- 可选模块只在当前应用获得快捷入口，不覆盖应用方法或生命周期字段。
local reserved = { file = true, current = true, publish = true }

function App:use(name, adapter, priority)
    editable(self)
    check.id(name, "module name")
    assert(not builtin[name] and not self.adapters[name], "duplicate module " .. name)
    check.type(adapter, "table", "adapter")
    check.type(adapter.prepare, "function", "adapter.prepare")
    if adapter.methods ~= nil then check.type(adapter.methods, "table", "adapter.methods") end
    if priority == nil then priority = 100 end
    self.adapters[name] = { adapter = adapter, priority = check.number(priority, "priority") }
    if self[name] == nil and not reserved[name] then
        self[name] = function(app) return app:module(name) end
    end
    return self
end

function App:module(name)
    editable(self)
    local entry = self.adapters[name]
    if not entry and builtin[name] then
        entry = { adapter = require("mdst." .. name), priority = builtin[name] }
        self.adapters[name] = entry
    end
    assert(entry, "unknown module " .. tostring(name))
    return setmetatable({ app = self, name = name, entry = entry }, Builder)
end

for name in pairs(builtin) do
    App[name] = function(self) return self:module(name) end
end

function Builder:finish()
    return self.app
end

local function enqueue(module, config)
    local queue = module.app.queue
    local item = {
        app = module.app, name = module.name, entry = module.entry,
        config = config, index = #queue + 1,
    }
    queue[item.index] = item
    module.entry.count = (module.entry.count or 0) + 1
    return setmetatable(item, Builder)
end

function Builder:new(config)
    editable(self.app)
    if config == nil then config = {} end
    return enqueue(self, copy(check.type(config, "table", self.name .. " config")))
end

function Builder:__index(key)
    if Builder[key] then return Builder[key] end
    local fn = self.entry.adapter.methods and self.entry.adapter.methods[key]
    if not fn then return nil end
    return function(builder, ...)
        editable(builder.app)
        assert(rawget(builder, "config"), "call :new() before :" .. key .. "()")
        return fn(builder, ...)
    end
end

function App:add(name, config)
    return self:module(name):new(config):finish()
end

-- Validate and copy the whole batch before appending its first declaration.
function App:add_many(name, configs)
    local module = self:module(name)
    local entries = {}
    for i, config in ipairs(check.list(configs, name .. " declarations")) do
        entries[i] = copy(check.type(config, "table", name .. " config[" .. i .. "]"))
    end
    for _, entry in ipairs(entries) do enqueue(module, entry) end
    return self
end

function App:send(to, namespace, name, ...)
    assert(self.state == "finished", "finish before sending RPC")
    return require("mdst.rpc").send(self.context, to, name, namespace, ...)
end

-- Keep the two passes separate. No registration runs until all declarations
-- have prepared successfully. A failed registration cannot safely be replayed.
local function prepare(app)
    local ctx = app.context
    local assets = rawget(ctx.env, "Assets")
    if assets ~= nil then check.list(assets, "env.Assets") end
    if app.file then
        local files = rawget(ctx.env, "PrefabFiles")
        if files == nil then files = {} end
        for _, file in ipairs(check.list(files, "env.PrefabFiles")) do
            assert(file ~= app.file, "duplicate prefab file " .. file)
        end
        app.publish = Bundle.collect(ctx, app.file)
    end
    table.sort(app.queue, function(a, b)
        if a.entry.priority == b.entry.priority then return a.index < b.index end
        return a.entry.priority < b.entry.priority
    end)
    for _, item in ipairs(app.queue) do
        app.current = item
        local register = item.entry.adapter.prepare(ctx, copy(item.config))
        item.register = check.type(register, "function", "prepare result")
    end
end

local function register(app)
    for _, item in ipairs(app.queue) do
        app.current = item
        item.register()
    end
    app.current = nil
    if app.publish then app.publish() end
    app.queue, app.publish = {}, nil
end

local function phase(app, name, fn, next_state)
    app.state = name
    local ok, message = pcall(fn, app)
    local item = app.current
    app.current = nil
    if not ok then
        app.state = "failed"
        local where = item and (" %s[%d]"):format(item.name, item.index) or ""
        app.context.failure = ("mdst %s%s: %s"):format(name, where, tostring(message))
        error(app.context.failure, 0)
    end
    app.state = next_state
    return app
end

function App:prepare()
    editable(self)
    return phase(self, "prepare", prepare, "ready")
end

function App:finish()
    if self.state == "finished" then return self end
    if self.state == "open" then self:prepare() end
    assert(self.state == "ready", "application is " .. self.state)
    return phase(self, "register", register, "finished")
end

local function new(env, args)
    local app = setmetatable({
        state = "open", adapters = {}, queue = {},
        context = Context.new(check.type(env, "table", "env")),
    }, App)
    return app:args(args)
end

return { new = new, export = Bundle.export }
