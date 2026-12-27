-- 一个控制器对应一个拥有者，一次只激活一个房间。临时实体不会进入存档。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id radius repeatable can_enter on_fail reward rooms",
    { room = "rooms" }
)
local Dungeon, Run = {}, {}
Dungeon.__index, Run.__index = Dungeon, Run

local function positive(n, label)
    assert(check.number(n, label) > 0, label .. " must be positive")
    return n
end

local function callbacks(t, names)
    for _, key in ipairs(names) do
        if t[key] ~= nil then check.type(t[key], "function", key) end
    end
end

local function validate(c)
    check.id(c.id, "dungeon.id")
    c.radius = c.radius == nil and 16 or positive(c.radius, "radius")
    if c.repeatable ~= nil then check.type(c.repeatable, "boolean", "repeatable") end
    callbacks(c, { "can_enter", "on_fail", "reward" })
    local seen, rooms = {}, {}
    for i, room in ipairs(check.list(c.rooms, "rooms")) do
        check.type(room, "table", "room")
        local id = check.id(room.id, "room.id")
        assert(not seen[id], "duplicate room " .. id)
        seen[id] = true
        callbacks(room, { "enter", "exit", "accept", "tick" })
        local trigger = room.trigger
        if trigger == nil then trigger = id end
        rooms[i] = {
            id = id, trigger = check.id(trigger, "trigger"), limit = positive(room.limit, "limit"),
            enter = room.enter, exit = room.exit, accept = room.accept, tick = room.tick,
        }
    end
    assert(#rooms > 0, "empty rooms")
    c.rooms = rooms
end

local function snapshot(value, depth)
    if type(value) == "number" then return check.number(value, "room data") end
    if type(value) == "boolean" or type(value) == "string" then return value end
    assert(type(value) == "table" and not getmetatable(value) and depth < 32, "invalid room data")
    local out = {}
    for key, item in pairs(value) do
        assert(type(key) == "string" or type(key) == "number" and key >= 1 and key % 1 == 0, "invalid room key")
        out[key] = snapshot(item, depth + 1)
    end
    return out
end

function Run:remaining()
    if self.state == "active" then
        return math.min(self.config.rooms[self.index].limit, math.max(0, self.deadline - self.adapter.now()))
    end
    return self.state == "paused" and self.left or 0
end

function Run:contains(target)
    if not self.x or not target or not target:IsValid() then return false end
    local x, _, z = target.Transform:GetWorldPosition()
    return (x - self.x)^2 + (z - self.z)^2 <= self.config.radius^2
end

function Run:track(inst)
    assert(self.state == "active" and not self.closing, "no active room")
    assert(inst and inst:IsValid() and inst ~= self.inst and not inst:HasTag("player"), "invalid room entity")
    inst.persists = false
    self.entities[inst] = true
    return inst
end

-- session 跨房间有效，ticket 只属于单个房间。两者均不可存档。
function Run:is_current(session)
    return session ~= nil and session == self.session and self.state == "active"
        and not self.closed and not self.closing and not self.pending
end

local function remove_entity(entity)
    if entity:IsValid() then entity:Remove() end
end

-- 先撤销令牌。即使某个引擎回调失败，也尝试完成其余清理，保留第一个错误。
local function clean(self, reason)
    local success, first = true, nil
    local function attempt(fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok and success then success, first = false, err end
    end
    self.ticket, self.closing = nil, true
    if self.task then attempt(self.task.Cancel, self.task) end
    self.task = nil
    local room = self.config.rooms[self.index]
    if room and room.exit then attempt(room.exit, self.inst, self, reason) end
    for entity in pairs(self.entities) do attempt(remove_entity, entity) end
    self.entities, self.runtime, self.closing = {}, {}, nil
    return success, first
end

local function fail(self, reason, cleaned)
    local active = self.state == "active"
    self.state, self.reason, self.session = "failed", reason, nil
    local ok, err = true, nil
    if active and not cleaned then ok, err = clean(self, reason) end
    if not ok then self.reason = "error" end
    local notify = self.config.on_fail
    if notify then
        local sent, message = pcall(notify, self.inst, self, self.reason)
        if ok and not sent then error(message, 0) end
    end
    if not ok then error(err, 0) end
    return false, reason
end

local function available(self)
    local inst = self.inst
    return inst:IsValid() and not inst:HasTag("playerghost")
        and not (inst.components.health and inst.components.health:IsDead())
end

local function check_run(self)
    if not available(self) then return fail(self, "dead") end
    if not self:contains(self.inst) then return fail(self, "outside") end
    if self:remaining() <= 0 then return fail(self, "timeout") end
    return true
end

-- 禁止房间回调递归推进或领奖，移除和死亡仍须在回调返回后完成清理。
local function locked(self, fn, ...)
    if self.closed or not self.adapter.ctx:need("TheWorld").ismastersim then return false, "inactive" end
    if self.busy then return false, "busy" end
    self.busy = true
    local ok, result, reason = pcall(fn, self, ...)
    if not ok and self.state == "active" then
        pcall(fail, self, "error")
    end
    self.busy = nil
    if self.pending then
        local pending = self.pending
        self.pending = nil
        local removed = pending == "remove"
        if removed then self:detach() else self:fail("dead") end
        if ok and self.state == "failed" then result, reason = false, self.reason end
    end
    if not ok then error(result, 0) end
    return result, reason
end

local function update(self, ticket)
    if self.ticket ~= ticket or not check_run(self) then return end
    local room = self.config.rooms[self.index]
    if room.tick and room.tick(self.inst, self) == false then fail(self, "lost") end
end

local function open(self, resume)
    local room = self.config.rooms[self.index]
    if not resume then self.data, self.left = {}, room.limit end
    self.state, self.deadline, self.reason = "active", self.adapter.now() + self.left, nil
    local ticket = {}
    self.ticket = ticket
    if room.enter and room.enter(self.inst, self, resume) == false then return fail(self, "blocked") end
    self.task = self.inst:DoPeriodicTask(.25, function() locked(self, update, ticket) end, .25)
    return true
end

local function enter(self)
    if self.state == "active" then return false, "active" end
    if self.state == "won" and not self.config.repeatable then return false, "won" end
    if not available(self) then return false, "dead" end
    local resume = self.state == "paused"
    if self.config.can_enter and not self.config.can_enter(self.inst, self, resume) then return false, "denied" end
    if resume then
        if not self:contains(self.inst) then return fail(self, "outside") end
        if self.left == 0 then return fail(self, "timeout") end
    else
        local x, _, z = self.inst.Transform:GetWorldPosition()
        self.x, self.z, self.index, self.serial = x, z, 1, self.serial + 1
    end
    self.session = {}
    return open(self, resume)
end

function Run:enter()
    return locked(self, enter)
end

local function trigger(self, event, payload, ticket)
    if self.state ~= "active" then return false, "inactive" end
    if ticket and ticket ~= self.ticket then return false, "stale" end
    local valid, reason = check_run(self)
    if not valid then return false, reason end
    local room = self.config.rooms[self.index]
    if event ~= room.trigger then return false, "wrong_trigger" end
    if room.accept and not room.accept(self.inst, self, payload) then return false, "rejected" end
    local cleaned, err = clean(self, "cleared")
    if not cleaned then
        pcall(fail, self, "error", true)
        error(err, 0)
    end
    if self.pending then return fail(self, self.pending == "remove" and "removed" or "dead", true) end
    if self.index < #self.config.rooms then
        self.index = self.index + 1
        return open(self, false)
    end
    self.state, self.wins, self.session = "won", self.wins + 1, nil
    if self.config.reward then self.config.reward(self.inst, self) end
    return true, "won"
end

function Run:trigger(event, payload, ticket)
    return locked(self, trigger, event, payload, ticket)
end

function Run:fail(reason)
    if self.state ~= "active" and self.state ~= "paused" then return false, "inactive" end
    local _, why = locked(self, fail, reason or "failed")
    return self.state == "failed", why
end

function Run:leave()
    return self:fail("left")
end

function Run:save()
    return {
        id = self.config.id, serial = self.serial, wins = self.wins, state = self.state,
        index = self.index, x = self.x, z = self.z, left = self:remaining(), data = snapshot(self.data, 0),
    }
end

local function integer(value, label)
    assert(check.number(value, label, 0) % 1 == 0, "invalid " .. label)
    return value
end

function Run:prepare_load(record)
    if self.closed or not self.adapter.ctx:need("TheWorld").ismastersim then return false, "inactive" end
    if self.busy then return false, "busy" end
    if self.state ~= "idle" then return false, "already_started" end
    check.type(record, "table", "dungeon")
    assert(self.config.id == record.id, "wrong dungeon id")
    local state = record.state
    if state == "active" then state = "paused" end
    assert(state == "idle" or state == "paused" or state == "won" or state == "failed", "invalid dungeon state")
    local wins, serial = integer(record.wins, "wins"), integer(record.serial, "serial")
    assert(wins <= serial, "invalid wins")
    local index = integer(record.index, "index")
    if state == "idle" then
        assert(serial == 0 and index == 0, "invalid idle state")
        assert(record.x == nil and record.z == nil, "idle dungeon has coordinates")
    else
        assert(serial > 0 and self.config.rooms[index], "invalid room")
        if state == "won" then
            assert(wins > 0 and index == #self.config.rooms, "invalid victory")
        else
            assert(wins < serial, "invalid serial")
        end
        check.number(record.x, "x")
        check.number(record.z, "z")
    end
    local room = self.config.rooms[index]
    local left = check.number(record.left, "left", 0, state == "paused" and room.limit or 0)
    local data = snapshot(check.type(record.data, "table", "data"), 0)
    return {
        set = { wins = wins, serial = serial, state = state, index = index,
            x = record.x, z = record.z, left = left, data = data },
        clear = state == "idle" and { "x", "z" } or nil,
    }
end

Run.load = require("mdst.persistence_group").load

function Run:detach()
    if self.closed then return end
    if self.busy then self.pending = "remove" return end
    self.closed = true
    self.inst:RemoveEventCallback("onremove", self.remove)
    self.inst:RemoveEventCallback("death", self.death)
    self.adapter.instances[self.inst] = nil
    if self.state == "active" or self.state == "paused" then fail(self, "removed") end
end

function Dungeon:attach(inst, id)
    assert(self.ctx, "register dungeon definitions first")
    if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
    if not inst or not inst:IsValid() then return nil, "invalid" end
    local config = assert(self.definitions[id], "unknown dungeon")
    local existing = self.instances[inst]
    if existing then
        assert(existing.config == config, "dungeon already attached")
        return existing
    end
    local run = setmetatable({
        inst = inst, config = config, adapter = self, state = "idle", serial = 0,
        index = 0, wins = 0, data = {}, runtime = {}, entities = {},
    }, Run)
    run.remove = function() run:detach() end
    run.death = function()
        if run.busy then run.pending = run.pending or "death" else run:fail("dead") end
    end
    self.instances[inst] = run
    inst:ListenForEvent("onremove", run.remove)
    inst:ListenForEvent("death", run.death)
    return run
end

function Dungeon.adapter()
    local adapter = setmetatable({ definitions = {}, instances = setmetatable({}, { __mode = "kv" }) }, Dungeon)
    function adapter.prepare(ctx, c)
        validate(c)
        ctx:claim("dungeon", c.id)
        local now = ctx:api("GetTime")
        assert(not adapter.ctx or adapter.ctx == ctx, "dungeon adapter already used")
        return function()
            adapter.ctx, adapter.now = ctx, now
            adapter.definitions[c.id] = c
        end
    end
    adapter.methods = methods
    adapter.nested_fields = { rooms = "id limit trigger enter tick accept exit" }
    return adapter
end

return Dungeon
