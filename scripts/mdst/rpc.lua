local check = require("mdst.check")

-- Direction describes the receiver. All peers install the same handlers.
local routes = {
    server = { "AddModRPCHandler", "GetModRPC", "SendModRPCToServer" },
    client = { "AddClientModRPCHandler", "GetClientModRPC", "SendModRPCToClient" },
    shard = { "AddShardModRPCHandler", "GetShardModRPC", "SendModRPCToShard" },
}

local function prepare(ctx, c)
    local route = assert(routes[c.to], "rpc.to must be server, client or shard")
    local namespace = c.namespace
    if namespace == nil then namespace = ctx:get("modname") end
    check.string(namespace, "namespace")
    local name = check.id(c.name, "rpc.name")
    ctx:claim("rpc " .. c.to .. " " .. namespace, name)
    local handler = check.type(c.fn, "function", "fn")
    if c.guard ~= nil then
        check.type(c.guard, "function", "guard")
        handler = function(...)
            if c.guard(...) then return c.fn(...) end
        end
    end
    local add = ctx:need(route[1])
    return function() add(namespace, name, handler) end
end

local function send(ctx, to, name, namespace, ...)
    local route = assert(routes[to], "invalid RPC receiver")
    local get, dispatch = ctx:need(route[2]), ctx:need(route[3])
    local id = assert(get(namespace or ctx:need("modname"), name), "unknown RPC " .. name)
    return dispatch(id, ...)
end

return { prepare = prepare, send = send }
