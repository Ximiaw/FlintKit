-- 选项只传序号和版本。目标、可见选项及跳转始终由主模拟端持有。
local check = require("mdst.check")
local methods = require("mdst.methods")("id start nodes range timeout guard on_change", nil, { node = "nodes" })
local Adapter = {}
Adapter.__index = Adapter

local function label(v, field)
    if type(v) ~= "function" then check.string(v, field) end
end

local function validate(ctx, c)
    ctx:claim("dialogue", check.id(c.id, "dialogue.id"))
    local nodes = check.type(c.nodes, "table", "nodes")
    assert(nodes[check.id(c.start, "start")], "unknown start node")
    if c.guard ~= nil then check.type(c.guard, "function", "guard") end
    if c.on_change ~= nil then check.type(c.on_change, "function", "on_change") end
    if c.timeout == nil then c.timeout = 30 end
    check.number(c.timeout, "timeout", 0.1)
    if c.range ~= nil then check.number(c.range, "range", 0) end
    for id, node in pairs(nodes) do
        check.id(id, "node id")
        check.type(node, "table", "node")
        label(node.text, "node.text")
        assert(#check.list(node.options, "options") > 0, "empty options")
        for _, option in ipairs(node.options) do
            check.type(option, "table", "option")
            label(option.label, "option.label")
            if option.next ~= nil then assert(nodes[check.id(option.next, "option.next")], "unknown next node") end
            if option.when ~= nil then check.type(option.when, "function", "option.when") end
            if option.run ~= nil then check.type(option.run, "function", "option.run") end
        end
    end
end

local function allowed(s)
    local p, target, c = s.player, s.target, s.config
    if not p:IsValid() or (target and not target:IsValid()) then return false end
    if c.range and (not target or p:GetDistanceSqToInst(target) > c.range ^ 2) then return false end
    return not c.guard or c.guard(p, target, s.node)
end

local function resolve(value, s)
    if type(value) == "function" then value = value(s.player, s.target) end
    return check.string(value, "dialogue text")
end

function Adapter:view(player)
    local s = self.sessions[player]
    if not s then return nil end
    local v = { text = s.text, options = {}, revision = s.revision, node = s.node, id = s.config.id }
    for i, title in ipairs(s.labels) do v.options[i] = title end
    return v
end

local function notify(self, s, reason)
    if s.config.on_change then s.config.on_change(s.player, self:view(s.player), reason, s.target) end
end

function Adapter:close(player, reason)
    local s = self.sessions[player]
    if not s then return false end
    self.sessions[player] = nil
    if s.timer then s.timer:Cancel() end
    player:RemoveEventCallback("onremove", s.stop)
    if s.target then s.target:RemoveEventCallback("onremove", s.stop) end
    notify(self, s, reason or "closed")
    return true
end

local function display(self, s, reason)
    local node = s.config.nodes[s.node]
    local labels, choices = {}, {}
    s.text = resolve(node.text, s)
    for _, option in ipairs(node.options) do
        if not option.when or option.when(s.player, s.target) then
            labels[#labels + 1], choices[#choices + 1] = resolve(option.label, s), option
        end
    end
    if #choices == 0 then
        self:close(s.player, "empty")
        return false, "empty"
    end
    self.serial = self.serial % 2147483647 + 1
    s.revision, s.labels, s.choices = self.serial, labels, choices
    if s.timer then s.timer:Cancel() end
    local revision = s.revision
    s.timer = s.player:DoTaskInTime(s.config.timeout, function()
        if self.sessions[s.player] == s and revision == s.revision then self:close(s.player, "timeout") end
    end)
    notify(self, s, reason)
    return true
end

local function step(self, s, option)
    if not allowed(s) then
        self:close(s.player, "denied")
        return false, "denied"
    end
    if not option then return display(self, s, "opened") end
    if option.when and not option.when(s.player, s.target) then
        display(self, s, "unavailable")
        return false, "unavailable"
    end
    local result
    if option.run then result = option.run(s.player, s.target) end
    if self.sessions[s.player] ~= s then return false, "closed" end
    if result == false then
        display(self, s, "rejected")
        return false, "rejected"
    end
    if not option.next then return self:close(s.player, "finished") end
    s.node = option.next
    return display(self, s, "advanced")
end

local function advance(self, s, option)
    s.busy = true
    local ok, success, reason = pcall(step, self, s, option)
    s.busy = nil
    if not ok then
        if self.sessions[s.player] == s then self:close(s.player, "error") end
        error(success, 0)
    end
    return success, reason
end

function Adapter:open(id, player, target)
    local c = assert(self.configs[id], "unknown dialogue")
    if not self.ctx:need("TheWorld").ismastersim then return false, "not_master" end
    if self.sessions[player] then return false, "busy" end
    if not player or not player:IsValid() or (target and not target:IsValid()) then return false, "invalid" end
    local s = { player = player, config = c, target = target, node = c.start }
    self.sessions[player] = s
    s.stop = function()
        if self.sessions[player] == s then self:close(player, "removed") end
    end
    player:ListenForEvent("onremove", s.stop)
    if target then target:ListenForEvent("onremove", s.stop) end
    return advance(self, s)
end

function Adapter:choose(player, revision, index)
    if not self.ctx:need("TheWorld").ismastersim then return false, "not_master" end
    local s = self.sessions[player]
    if not s or revision ~= s.revision then return false, "stale" end
    if s.busy then return false, "busy" end
    if type(index) ~= "number" or not s.choices[index] then return false, "invalid" end
    return advance(self, s, s.choices[index])
end

local function adapter()
    local a = setmetatable({ methods = methods, configs = {}, sessions = {}, serial = 0 }, Adapter)
    a.nested_fields = {
        nodes = { config_fields = "text options", nested_fields = { options = "label next when run" } },
    }
    function a.prepare(ctx, c)
        validate(ctx, c)
        return function() a.ctx, a.configs[c.id] = ctx, c end
    end
    return a
end

return { adapter = adapter }
