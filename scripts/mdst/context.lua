local check = require("mdst.check")
local Context = {}
Context.__index = Context

function Context.new(env, args)
    local global = rawget(env, "GLOBAL")
    if global ~= nil then check.type(global, "table", "env.GLOBAL") end
    return setmetatable({
        env = env, global = global or env, args = args,
        claimed = {}, maps = {},
    }, Context)
end

-- DST's strict globals may throw on reads of undeclared optional fields.
function Context:get(name)
    local value = rawget(self.env, name)
    if value == nil then value = rawget(self.global, name) end
    return value
end

function Context:need(name)
    local value = self:get(name)
    assert(value ~= nil, "missing DST API " .. name)
    return value
end

function Context:module(name)
    return (self:get("require") or require)(name)
end

function Context:claim(kind, id)
    local ids = self.claimed[kind] or {}
    assert(not ids[id], "duplicate " .. kind .. " " .. id)
    ids[id] = true
    self.claimed[kind] = ids
end

function Context:registrar()
    return self.collect or self:need("RegisterPrefabs")
end

function Context:strings(path, text)
    local node = self:need("STRINGS")
    for i = 1, #path - 1 do
        local key = path[i]
        if node[key] == nil then node[key] = {} end
        node = check.type(node[key], "table", "STRINGS." .. table.concat(path, ".", 1, i))
    end
    node[path[#path]] = text
end

function Context:assets(list)
    if not list or #list == 0 then return end
    local assets = rawget(self.env, "Assets") or {}
    self.env.Assets = assets
    if not self.seen then
        self.seen = {}
        for _, asset in ipairs(assets) do self.seen[asset] = true end
    end
    for _, asset in ipairs(list) do
        if not self.seen[asset] then
            assets[#assets + 1] = asset
            self.seen[asset] = true
        end
    end
end

function Context:minimap(path)
    if not self.maps[path] then
        self:need("AddMinimapAtlas")(path)
        self.maps[path] = true
    end
end

return Context
