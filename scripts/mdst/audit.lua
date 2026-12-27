-- 可选字段检查与编辑器元数据。不会执行 prepare 或读取任何 DST API。
local check = require("mdst.check")
local Audit = {}

function Audit.fields(adapter)
    local names, result = adapter.config_fields, {}
    if names == false then return nil end
    if names ~= nil then
        for name in check.string(names, "config_fields"):gmatch("%S+") do
            result[check.id(name, "config field")] = true
        end
    else
        for key in pairs(adapter.methods or {}) do
            local name = type(key) == "string" and key:match("^set_(.+)$")
            if name then result[name] = true end
        end
    end
    if next(result) then return result end
end

-- 规则跟随适配器，避免模块别名和同名扩展相互影响。只检查明确列出的集合元素。
local function schema(adapter, nested, active)
    local fields = Audit.fields(adapter)
    if not fields then return nil end
    local rule = { fields = fields, children = {} }
    if not nested or adapter.nested_fields == nil then return rule end
    assert(not active[adapter], "cycle in nested_fields")
    active[adapter] = true
    for key, spec in pairs(check.type(adapter.nested_fields, "table", "nested_fields")) do
        assert(fields[key], "undeclared collection " .. tostring(key))
        if type(spec) == "string" then spec = { config_fields = spec } end
        check.type(spec, "table", "nested_fields." .. key)
        rule.children[key] = assert(schema(spec, true, active), "missing fields for " .. key)
    end
    active[adapter] = nil
    return rule
end

-- 只提示唯一的单字符增删、替换或相邻调换，不猜测业务语义。
local function near(a, b)
    if #a > #b then a, b = b, a end
    if #b - #a > 1 then return false end
    local i = 1
    while i <= #a and a:byte(i) == b:byte(i) do i = i + 1 end
    if #a < #b then return a:sub(i) == b:sub(i + 1) end
    return a:sub(i + 1) == b:sub(i + 1)
        or (a:sub(i, i + 1) == b:sub(i, i + 1):reverse() and a:sub(i + 2) == b:sub(i + 2))
end

local function hint(key, fields)
    if type(key) ~= "string" then return "" end
    local candidate
    for name in pairs(fields) do
        if near(key, name) then
            if candidate then return "" end
            candidate = name
        end
    end
    if candidate then return " (did you mean " .. candidate .. "?)" end
    return ""
end

local function suffix(key)
    if type(key) == "string" then
        if key:match("^[%a_][%w_]*$") then return "." .. key end
        return ("[%q]"):format(key)
    end
    if type(key) == "number" or type(key) == "boolean" then return "[" .. tostring(key) .. "]" end
    return "[<" .. type(key) .. ">]"
end

local function inspect(issues, config, rule, path, root)
    -- next 只取实际声明的键，不触发嵌套对象的 __pairs 或 __index。
    for key, value in next, config do
        local child = rule.children[key]
        if not rule.fields[key] then
            local where = path .. suffix(key) .. ": unknown field"
            if root and type(key) == "string" then where = path .. ": unknown field " .. key end
            issues[#issues + 1] = where .. hint(key, rule.fields)
        elseif child and type(value) == "table" then
            for id, record in next, value do
                if type(record) == "table" then
                    inspect(issues, record, child, path .. suffix(key) .. suffix(id))
                end
            end
        end
    end
end

function Audit.scan(app, options)
    assert(app.state == "open", "audit before prepare")
    if options ~= nil then check.type(options, "table", "audit options") end
    local nested = options and options.nested
    if nested ~= nil then check.type(nested, "boolean", "audit nested") end
    local cache, issues = {}, {}
    for _, item in ipairs(app.queue) do
        local module = item.name
        if cache[module] == nil then cache[module] = schema(item.entry.adapter, nested ~= false, {}) or false end
        if cache[module] then
            local unknown = {}
            inspect(unknown, item.config, cache[module], ("%s[%d]"):format(module, item.index), true)
            table.sort(unknown)
            for _, message in ipairs(unknown) do issues[#issues + 1] = message end
        end
    end
    return issues
end

function Audit.check(app, options)
    local issues = Audit.scan(app, options)
    if #issues > 0 then error(table.concat(issues, "\n"), 2) end
    return app
end

return Audit
