-- 单个控制器和组合读档共用一份校验逻辑。准备时只生成候选字段，不改动实体。
local check = require("mdst.check")
local Group = {}

local function apply(target, plan)
    -- 提交阶段不调用用户代码，不能因 __newindex 观察到半份进度。
    for key, value in pairs(plan.set) do rawset(target, key, value) end
    if plan.clear then
        for _, key in ipairs(plan.clear) do rawset(target, key, nil) end
    end
end

-- 保留各模块直接 :load 的返回值和抛错行为。
function Group.commit(self, plan, result)
    if plan then
        apply(self, plan)
        if plan.notify then plan.notify() end
    end
    local ok = plan ~= false and plan ~= nil
    if result ~= nil then return ok, result end
    return ok
end

function Group.load(self, data)
    return Group.commit(self, self:prepare_load(data))
end

local function plain(value, label)
    check.type(value, "table", label)
    assert(getmetatable(value) == nil, label .. " must be a plain table")
    return value
end

local function prepare(target, data)
    check.type(target.prepare_load, "function", "prepare_load")
    local plan, reason = target:prepare_load(data)
    assert(plan, reason or "load rejected")
    for key in pairs(plain(plan, "plan")) do
        assert(key == "set" or key == "clear" or key == "notify", "unknown plan field " .. tostring(key))
    end
    for key in pairs(plain(plan.set, "set")) do check.string(key, "set field") end
    if plan.clear ~= nil then
        local seen = {}
        for _, key in ipairs(check.list(plain(plan.clear, "clear"), "clear")) do
            check.string(key, "clear field")
            assert(not seen[key] and plan.set[key] == nil, "conflicting clear field " .. key)
            seen[key] = true
        end
    end
    if plan.notify ~= nil then check.type(plan.notify, "function", "notify") end
    return plan
end

function Group.restore(owner, names, data, fields)
    local keys, targets, batch = {}, { [owner] = true }, {}
    local function claim(key)
        check.string(key, "load key")
        assert(not keys[key], "duplicate load key " .. key)
        assert(data[key] ~= nil, "missing load data " .. key)
        keys[key] = true
    end
    if fields == nil then fields = {} end
    local values = {}
    for _, key in ipairs(check.list(fields, "fields")) do
        claim(key)
        values[key] = data[key]
    end
    for _, key in ipairs(check.list(names, "controllers")) do
        claim(key)
        local target = check.type(owner[key], "table", "controller " .. key)
        assert(not targets[target], "duplicate controller " .. key)
        targets[target] = true
        local ok, plan = pcall(prepare, target, data[key])
        if not ok then error("prepare_load " .. key .. ": " .. tostring(plan), 0) end
        batch[#batch + 1] = { key = key, target = target, plan = plan }
    end

    apply(owner, { set = values })
    for _, entry in ipairs(batch) do apply(entry.target, entry.plan) end

    -- 通知只能看到提交后的完整状态。通知出错不能阻止其余控制器恢复计时器。
    local warnings = {}
    for _, entry in ipairs(batch) do
        if entry.plan.notify then
            local ok, message = pcall(entry.plan.notify)
            if not ok then warnings[#warnings + 1] = entry.key .. ": " .. tostring(message) end
        end
    end
    if #warnings > 0 then
        local message = "load notifications failed: " .. table.concat(warnings, ", ")
        print("[mdst.persistence] " .. message)
        return message
    end
end

return Group
