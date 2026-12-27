local check = require("mdst.check")
local Context = {}
Context.__index = Context

function Context.new(env, args)
    local global = rawget(env, "GLOBAL")
    if global ~= nil then check.type(global, "table", "env.GLOBAL") end
    return setmetatable({
        env = env, global = global or env, args = args,
        claimed = {}, maps = {}, paths = {},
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

-- Class constructors such as Prefab and Ingredient are callable tables.
function Context:api(name)
    local value = self:need(name)
    if type(value) == "function" then return value end
    local mt = getmetatable(value)
    assert(type(mt) == "table" and type(mt.__call) == "function", name .. " must be callable")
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
    return assert(self.collect, "app:prefab_file(id) is required to publish prefabs")
end

-- Reserve paths during preflight, including names emitted by other adapters.
function Context:text(path, text)
    local node = check.type(self:need("STRINGS"), "table", "STRINGS")
    check.type(text, "string", "text")
    assert(#path > 0, "empty STRINGS path")
    for i, key in ipairs(path) do
        local id = table.concat(path, "\0", 1, i)
        local leaf = i == #path
        if self.paths[id] then
            assert(not leaf and self.paths[id] == "branch", "conflicting STRINGS path " .. key)
        end
        self.paths[id] = leaf and "leaf" or "branch"
        node = node and node[key]
        if node ~= nil then
            assert(leaf ~= (type(node) == "table"), "incompatible STRINGS path " .. key)
        end
    end
    return function()
        local parent = self:need("STRINGS")
        for i = 1, #path - 1 do
            local key = path[i]
            if parent[key] == nil then parent[key] = {} end
            parent = parent[key]
        end
        parent[path[#path]] = text
    end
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
