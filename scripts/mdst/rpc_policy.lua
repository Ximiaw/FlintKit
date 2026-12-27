-- 可选的服务端传输约束。业务权限依旧由 guard 判定。
local check = require("mdst.check")

local function compile(spec)
    check.type(spec, "table", "rpc.params entry")
    local kind = spec.type
    assert(kind == "integer" or kind == "number" or kind == "string" or kind == "boolean", "invalid rpc param type")
    local bounds = kind == "string" and 0 or nil
    if spec.min ~= nil or spec.max ~= nil then
        assert(kind ~= "boolean", "boolean cannot have bounds")
        if spec.min ~= nil then check.number(spec.min, "min", bounds) end
        if spec.max ~= nil then check.number(spec.max, "max", spec.min or bounds) end
    end
    return function(value)
        if kind == "boolean" then return type(value) == "boolean" end
        if kind == "string" then
            if type(value) ~= "string" or value:find("\0", 1, true) then return false end
            value = #value
        else
            if type(value) ~= "number" or not (value > -math.huge and value < math.huge) then return false end
            if kind == "integer" and value % 1 ~= 0 then return false end
        end
        return (not spec.min or value >= spec.min) and (not spec.max or value <= spec.max)
    end
end

return function(ctx, c)
    if c.params == nil and c.interval == nil then
        if not c.guard then return c.fn end
        return function(...)
            if c.guard(...) then return c.fn(...) end
        end
    end
    assert(c.to == "server", "params and interval require server RPC")
    local validators, clock, next_time = {}, nil, setmetatable({}, { __mode = "k" })
    if c.params ~= nil then
        for i, spec in ipairs(check.list(c.params, "rpc.params")) do validators[i] = compile(spec) end
    end
    if c.interval ~= nil then
        check.number(c.interval, "rpc.interval", 0)
        clock = ctx:api("GetTime")
    end
    return function(player, ...)
        if type(player) ~= "table" or not player.IsValid or not player:IsValid() then return end
        if c.params then
            if select("#", ...) ~= #validators then return end
            for i, validate in ipairs(validators) do
                if not validate(select(i, ...)) then return end
            end
        end
        if clock then
            local now = clock()
            if next_time[player] and next_time[player] > now then return end
            next_time[player] = now + c.interval
        end
        if not c.guard or c.guard(player, ...) then return c.fn(player, ...) end
    end
end
