-- 特效只生成在指定端。网络特效交给引擎复制，本地特效由 HUD 或 dirty 事件触发。
local check = require("mdst.check")
local methods = require("mdst.methods")

local function prepare(ctx, c, definitions)
    ctx:claim("effects", check.id(c.id, "effects.id"))
    check.id(c.prefab, "effects.prefab")
    if c.side == nil then c.side = "master" end
    assert(c.side == "master" or c.side == "local", "invalid effects.side")
    if c.follow ~= nil then check.type(c.follow, "boolean", "effects.follow") end
    if c.sound ~= nil then check.string(c.sound, "effects.sound") end
    if c.configure ~= nil then check.type(c.configure, "function", "effects.configure") end
    for _, key in ipairs({ "duration", "scale" }) do
        if c[key] ~= nil then
            assert(check.number(c[key], "effects." .. key) > 0, "effects." .. key .. " must be positive")
        end
    end
    if c.offset == nil then c.offset = { 0, 0, 0 } end
    assert(#check.list(c.offset, "effects.offset") == 3, "expected effects.offset {x, y, z}")
    for _, v in ipairs(c.offset) do check.number(v, "effects.offset") end

    -- 原生 fx 列表中的代理会回池重用。不能额外安排 Remove，也不能由客户端本地创建。
    if c.duration or c.side == "local" then
        for _, def in ipairs(ctx:module("fx")) do
            assert(c.prefab ~= def.name, "pooled effect requires master side and engine lifetime")
        end
    end
    local spawn = ctx:api("SpawnPrefab")
    return function()
        definitions[c.id] = { ctx = ctx, spawn = spawn, config = c }
    end
end

local function position(c, target)
    if type(target) ~= "table" then return end
    local x, y, z
    if target.Transform then
        if not target:IsValid() then return end
        if c.follow then
            if not target.entity then return end
            x, y, z = 0, 0, 0
        else
            x, y, z = target.Transform:GetWorldPosition()
        end
    elseif not c.follow then
        x, y, z = target.x, target.y, target.z
        if y == nil then y = 0 end
    end
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return end
    local offset = c.offset
    x, y, z = x + offset[1], y + offset[2], z + offset[3]
    if math.abs(x) < math.huge and math.abs(y) < math.huge and math.abs(z) < math.huge then
        return x, y, z
    end
end

local function play(self, id, target, data)
    local def = self.definitions[id]
    if not def then return nil, "unknown" end
    local c, ctx = def.config, def.ctx
    local world = ctx:get("TheWorld")
    if not world or (c.side == "master" and not world.ismastersim)
        or (c.side == "local" and ctx:need("TheNet"):IsDedicated()) then
        return nil, "side"
    end
    local x, y, z = position(c, target)
    if not x then return nil, "target" end
    local fx = def.spawn(c.prefab)
    if not fx then return nil, "spawn" end
    fx.persists = false
    if c.follow then fx.entity:SetParent(target.entity) end
    fx.Transform:SetPosition(x, y, z)
    if c.scale then fx.Transform:SetScale(c.scale, c.scale, c.scale) end
    if c.duration then fx:DoTaskInTime(c.duration, function(inst) inst:Remove() end) end
    if c.configure then c.configure(fx, target, data) end
    if c.sound then
        local emitter = fx.SoundEmitter or target.SoundEmitter
        if emitter then emitter:PlaySound(c.sound) end
    end
    return fx
end

local function adapter()
    local definitions = {}
    return {
        definitions = definitions,
        methods = methods("id prefab side offset follow scale duration sound configure"),
        prepare = function(ctx, c) return prepare(ctx, c, definitions) end,
        play = play,
    }
end

return { adapter = adapter }
