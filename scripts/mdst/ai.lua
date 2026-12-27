-- 反应式行为树。节点仅保存定义，计时与黑板均属于实体。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id range interval manual candidates filter score states initial",
    nil,
    { state = "states" }
)
local AI, Agent = {}, {}
AI.__index, Agent.__index = AI, Agent

local function positive(n, name)
    assert(check.number(n, name) > 0, name .. " must be positive")
    return n
end

local function compile(node, states, depth)
    check.type(node, "table", "node")
    assert(depth <= 32, "AI tree too deep or cyclic")
    local kind = node.kind
    local result = { kind = kind }
    if kind == "selector" or kind == "sequence" then
        result.children = {}
        for i, child in ipairs(check.list(node.children, "children")) do
            result.children[i] = compile(child, states, depth + 1)
        end
        assert(#result.children > 0, "empty AI branch")
    elseif kind == "condition" or kind == "action" then
        result.fn = check.type(node.fn, "function", kind)
    elseif kind == "transition" then
        assert(states[check.id(node.to, "to")], "unknown AI transition")
        result.to = node.to
    elseif kind == "wait" or kind == "cooldown" then
        result.seconds = positive(node.seconds, "seconds")
        if kind == "cooldown" then result.child = compile(node.child, states, depth + 1) end
    else
        error("unknown AI node " .. tostring(kind))
    end
    return result
end

local function validate(c)
    check.id(c.id, "ai.id")
    c.range = c.range == nil and 16 or positive(c.range, "range")
    c.interval = c.interval == nil and .25 or positive(c.interval, "interval")
    if c.manual ~= nil then check.type(c.manual, "boolean", "manual") end
    for _, name in ipairs({ "candidates", "filter", "score" }) do
        if c[name] ~= nil then check.type(c[name], "function", name) end
    end
    local states = {}
    for id, state in pairs(check.type(c.states, "table", "states")) do
        check.id(id, "state")
        check.type(state, "table", "state")
        local copy = { tree = compile(state.tree, c.states, 1) }
        for _, name in ipairs({ "enter", "exit" }) do
            if state[name] ~= nil then copy[name] = check.type(state[name], "function", name) end
        end
        states[id] = copy
    end
    assert(states[check.id(c.initial, "initial")], "unknown initial state")
    c.states = states
end

local function live(self)
    return not self.closed and self.adapter.ctx:need("TheWorld").ismastersim and self.inst:IsValid()
end

function Agent:elapsed()
    return math.max(0, self.adapter.now() - self.since)
end

-- 自定义候选可以是没有生命组件的实体。死亡、幽灵和不可选目标始终排除。
function Agent:pick()
    if not live(self) then return end
    local inst, c = self.inst, self.config
    local list
    if c.candidates then list = c.candidates(inst, self) else list = self.adapter.ctx:need("AllPlayers") end
    local best, highest, nearest
    for _, target in ipairs(list) do
        if target ~= inst and target:IsValid() and not target:HasTag("playerghost")
            and not target:HasTag("INLIMBO") and not target:HasTag("notarget")
            and not (target.components.health and target.components.health:IsDead()) then
            local d = inst:GetDistanceSqToInst(target)
            if d <= c.range ^ 2 and (not c.filter or c.filter(inst, target, self)) then
                local score = c.score and check.number(c.score(inst, target, self), "score") or 0
                if not best or score > highest or score == highest and d < nearest then
                    best, highest, nearest = target, score, d
                end
            end
        end
    end
    return best
end

local function transition(self, id)
    local prev, states = self.state, self.config.states
    if prev and states[prev].exit then states[prev].exit(self.inst, id, self) end
    if self.closed then return false end
    self.state, self.since, self.waits, self.cooldowns = id, self.adapter.now(), {}, {}
    if states[id].enter then states[id].enter(self.inst, prev, self) end
    return true
end

function Agent:transition(id)
    if not live(self) or self.changing or id == self.state then return false end
    assert(self.config.states[id], "unknown AI state")
    self.changing = true
    local ok, result = pcall(transition, self, id)
    self.changing = nil
    if not ok then error(result, 0) end
    return result
end

-- 返回 true、false 或 "running"。优先级更高的分支可在下一轮打断等待中的分支。
local function evaluate(self, node, now, waits)
    local kind = node.kind
    if kind == "selector" or kind == "sequence" then
        local proceed = kind == "sequence"
        for _, child in ipairs(node.children) do
            local epoch = self.waits
            local result = evaluate(self, child, now, waits)
            if self.closed or self.waits ~= epoch or result ~= proceed then return result end
        end
        return proceed
    elseif kind == "transition" then
        return self:transition(node.to)
    elseif kind == "wait" then
        local due = self.waits[node] or now + node.seconds
        waits[node] = due
        if now >= due then return true end
        return "running"
    elseif kind == "cooldown" then
        if (self.cooldowns[node] or -math.huge) > now then return false end
        local cd = self.cooldowns
        local result = evaluate(self, node.child, now, waits)
        if result == true then cd[node] = now + node.seconds end
        return result
    end
    local result = node.fn(self.inst, self.target, self)
    if kind == "condition" then return not not result end
    assert(result == nil or result == true or result == false or result == "running", "invalid action result")
    return result == nil or result
end

local function decide(self)
    local picked = self:pick()
    if self.target ~= picked then self.waits = {} end
    self.target = picked
    local prev, next_waits = self.waits, {}
    local result = evaluate(self, self.config.states[self.state].tree, self.adapter.now(), next_waits)
    if not self.closed and self.waits == prev then self.waits = result == "running" and next_waits or {} end
    return result
end

function Agent:tick()
    if not live(self) or self.busy or self.changing then return false end
    self.busy = true
    local ok, result = pcall(decide, self)
    self.busy = nil
    if not ok then error(result, 0) end
    return result
end

function Agent:detach()
    if self.closed then return end
    self.closed = true
    if self.task then self.task:Cancel() end
    self.inst:RemoveEventCallback("onremove", self.remove)
    self.inst:RemoveEventCallback("death", self.remove)
    self.adapter.instances[self.inst] = nil
    local state = self.config.states[self.state]
    self.task, self.target = nil, nil
    if state and state.exit and not self.changing then state.exit(self.inst, nil, self) end
end

function AI:attach(inst, id)
    assert(self.ctx, "register AI definitions first")
    if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
    if not inst or not inst:IsValid() then return nil, "invalid" end
    local config = assert(self.definitions[id], "unknown AI")
    local existing = self.instances[inst]
    if existing then
        assert(existing.config == config, "AI already attached")
        return existing
    end
    local agent = setmetatable({ inst = inst, adapter = self, config = config, memory = {} }, Agent)
    agent.remove = function() agent:detach() end
    self.instances[inst] = agent
    inst:ListenForEvent("onremove", agent.remove)
    inst:ListenForEvent("death", agent.remove)
    local ok, err = pcall(agent.transition, agent, config.initial)
    if not ok then
        agent:detach()
        error(err, 0)
    end
    if not config.manual and not agent.closed then
        agent.task = inst:DoPeriodicTask(config.interval, function() agent:tick() end, config.interval)
    end
    return agent
end

function AI.adapter()
    local adapter = setmetatable({ definitions = {}, instances = setmetatable({}, { __mode = "kv" }) }, AI)
    function adapter.prepare(ctx, c)
        validate(c)
        ctx:claim("ai", c.id)
        local now = ctx:api("GetTime")
        assert(not adapter.ctx or adapter.ctx == ctx, "AI adapter already used")
        return function()
            adapter.ctx, adapter.now = ctx, now
            adapter.definitions[c.id] = c
        end
    end
    adapter.methods = methods
    return adapter
end

return AI
