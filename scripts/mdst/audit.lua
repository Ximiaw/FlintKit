-- 可选的顶层字段检查与编辑器元数据。不会执行 prepare 或读取任何 DST API。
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

function Audit.scan(app)
    assert(app.state == "open", "audit before prepare")
    local cache, issues = {}, {}
    for _, item in ipairs(app.queue) do
        local module = item.name
        if cache[module] == nil then cache[module] = Audit.fields(item.entry.adapter) or false end
        local fields = cache[module]
        if fields then
            local unknown = {}
            for key in pairs(item.config) do
                if not fields[key] then unknown[#unknown + 1] = tostring(key) end
            end
            table.sort(unknown)
            for _, name in ipairs(unknown) do
                issues[#issues + 1] = ("%s[%d]: unknown field %s"):format(module, item.index, name)
            end
        end
    end
    return issues
end

function Audit.check(app)
    local issues = Audit.scan(app)
    if #issues > 0 then error(table.concat(issues, "\n"), 2) end
    return app
end

return Audit
