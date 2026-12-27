-- 只输出模块名、声明顺序和计数。检查不会触发 prepare、回调或读取存档。
local function inspect(app)
    local view = { state = app.state, file = app.file, failure = app.context.failure,
        modules = {}, order = {}, claims = {} }
    for name, entry in pairs(app.adapters) do
        view.modules[name] = { priority = entry.priority, count = entry.count or 0 }
    end
    for _, item in ipairs(app.queue) do
        view.order[#view.order + 1] = { index = item.index, name = item.name, priority = item.entry.priority }
    end
    table.sort(view.order, function(a, b)
        if a.priority == b.priority then return a.index < b.index end
        return a.priority < b.priority
    end)
    for kind, ids in pairs(app.context.claimed) do
        local list = {}
        for id in pairs(ids) do list[#list + 1] = id end
        table.sort(list)
        view.claims[kind] = list
    end
    return view
end
return inspect
