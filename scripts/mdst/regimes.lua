-- 互斥世界规则。定义按应用保存，运行数据和计时器仅属于一个世界实例。
local check = require("mdst.check")
local methods = require("mdst.methods")("id enter tick leave")
local Regimes = {}
local Controller = {}
Controller.__index = Controller

function Regimes.adapter()
    local definitions = {}
    local function prepare(ctx, c)
        local id = check.id(c.id, "regime.id")
        ctx:claim("regime", id)
        for _, callback in ipairs({ "enter", "tick", "leave" }) do
            if c[callback] ~= nil then check.type(c[callback], "function", callback) end
        end
        return function() definitions[id] = c end
    end
    return { methods = methods, prepare = prepare, definitions = definitions }
end

-- 可用作 DST 世界组件的构造函数，组件文件需由模组自行命名。
-- LoadComponent 会把世界监听方法写在组件类上，必须返回可调用的表。
Regimes.controller = setmetatable(Controller, {
    __call = function(class, world)
        return setmetatable({ inst = world, world = world }, class)
    end,
})

function Controller:Configure(definitions, players)
    assert(not self.definitions, "regimes already configured")
    self.definitions = definitions
    self.players = players
end

function Controller:CanSet(id)
    return not self.busy and id ~= self.world.fk_regime and (id == nil or self.definitions[id] ~= nil)
end

local function transition(self, id, saved)
    local world = self.world
    local current = self.definitions[world.fk_regime]
    if current and current.leave then current.leave(world, world.fk_regime_state) end
    world.fk_regime = id
    world.fk_regime_state = id and (saved or {}) or nil
    local rule = self.definitions[id]
    if rule and rule.enter then rule.enter(world, world.fk_regime_state, saved ~= nil) end
    world:PushEvent("fk_regime_changed", { id = id, resuming = saved ~= nil })
end

function Controller:Set(id, saved)
    if not self:CanSet(id) then return false end
    self.busy = true
    local ok, err = pcall(transition, self, id, saved)
    self.busy = nil
    if not ok then error(err, 0) end
    return true
end

function Controller:Tick()
    local world = self.world
    local rule = self.definitions[world.fk_regime]
    if rule and rule.tick then rule.tick(world, world.fk_regime_state, self.players()) end
end

function Controller:OnSave()
    if self.pending then return self.pending end
    if self.world.fk_regime then
        return { id = self.world.fk_regime, state = self.world.fk_regime_state }
    end
end

function Controller:OnLoad(data)
    if data and self.definitions[data.id] then self.pending = data end
end

function Controller:OnPostInit()
    if self.timer then return end
    if self.pending then
        local data = self.pending
        self.pending = nil
        self:Set(data.id, data.state or {})
    end
    self.timer = self.world:DoPeriodicTask(1, function() self:Tick() end)
end

function Controller:OnRemoveFromEntity()
    if self.timer then self.timer:Cancel() end
    self.timer = nil
end

return Regimes
