-- 适配器只列出公开字段。字段值仍由 prepare 统一校验。
local check = require("mdst.check")

local function setter(field)
    return function(self, value)
        self.config[field] = value
        return self
    end
end

local function append(field)
    return function(self, value)
        assert(value ~= nil, field .. " entry is missing")
        local src, dest = self.config[field], {}
        if src ~= nil then
            for i, entry in ipairs(check.list(src, field)) do dest[i] = entry end
        end
        dest[#dest + 1] = value
        self.config[field] = dest
        return self
    end
end

local function insert(field)
    return function(self, key, value)
        assert(key ~= nil and value ~= nil, field .. " requires a key and a value")
        local src, dest = self.config[field], {}
        if src ~= nil then
            for k, entry in pairs(check.type(src, "table", field)) do dest[k] = entry end
        end
        assert(dest[key] == nil, "duplicate " .. field .. " key " .. tostring(key))
        dest[key] = value
        self.config[field] = dest
        return self
    end
end

-- lists 和 maps 按单数方法后缀映射到配置字段，例如 { phase = "phases" }。
return function(fields, lists, maps)
    local methods = {}
    local function bind(name, fn)
        assert(not methods[name], "duplicate builder method " .. name)
        methods[name] = fn
    end
    for field in check.string(fields, "fields"):gmatch("%S+") do
        bind("set_" .. check.id(field, "field"), setter(field))
    end
    local function additions(names, factory)
        if names == nil then return end
        for name, field in pairs(check.type(names, "table", "additions")) do
            assert(methods["set_" .. check.id(field, "field")], "undeclared field " .. field)
            bind("add_" .. check.id(name, "method"), factory(field))
        end
    end
    additions(lists, append)
    additions(maps, insert)
    return methods
end
