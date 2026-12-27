-- 只预检声明，不加载客户端 widgets。运行时的列表数据在 ui_list 中检查。
local check = require("mdst.check")

local function count(n, field, limit)
    check.number(n, field, 1, limit)
    assert(n % 1 == 0, field .. " must be an integer")
    return n
end

local function text(value, field)
    if type(value) == "function" then return value end
    return check.string(value, field)
end

local function list(c)
    check.type(c, "table", "list")
    local l = {
        items = check.type(c.items, "function", "list.items"),
        choose = check.type(c.choose, "function", "list.choose"),
        size = c.size == nil and 4 or count(c.size, "list.size", 10),
        empty = c.empty == nil and "暂无内容" or check.string(c.empty, "list.empty"),
    }
    if c.confirm ~= nil then l.confirm = text(c.confirm, "list.confirm") end
    return l
end

local function page(ctx, cfg, spec, single)
    check.type(spec, "table", "page")
    local id = single and cfg.id or check.id(spec.id, "page.id")
    ctx:claim("ui.page." .. cfg.id, id)
    local c = { id = id, title = check.string(spec.title, "title"), actions = {}, rows = {}, columns = cfg.columns }
    if spec.icon ~= nil then c.icon = check.string(spec.icon, "icon") end
    if spec.columns ~= nil then c.columns = count(spec.columns, "columns", 8) end
    if spec.meter ~= nil then c.meter = check.type(spec.meter, "function", "meter") end
    if spec.rows ~= nil then
        for i, fn in ipairs(check.list(spec.rows, "rows")) do c.rows[i] = check.type(fn, "function", "row") end
    end
    if spec.list ~= nil then
        c.list = list(spec.list)
        c.has_hint, c.has_confirm = true, c.list.confirm ~= nil
    end
    if spec.actions ~= nil then
        for i, item in ipairs(check.list(spec.actions, "actions")) do
            check.type(item, "table", "action")
            ctx:claim("ui.action." .. cfg.id, check.id(item.id, "action.id"))
            local a = {
                id = item.id, click = check.type(item.click, "function", "click"), label = text(item.label, "label"),
            }
            if item.enabled ~= nil then a.enabled = check.type(item.enabled, "function", "enabled") end
            if item.hint ~= nil then
                a.hint = text(item.hint, "hint")
                c.has_hint = true
            end
            if item.confirm ~= nil then
                a.confirm = text(item.confirm, "confirm")
                c.has_confirm = true
            end
            c.actions[i] = a
        end
    end
    assert(#c.rows + #c.actions > 0 or c.meter or c.list, "empty panel")
    return c
end

return function(ctx, c)
    local id = check.id(c.id, "ui.id")
    ctx:claim("ui", id)
    local cfg = { id = id, title = check.string(c.title, "ui.title"), pages = {}, events = {} }
    cfg.anchor = c.anchor == nil and "topleft" or check.string(c.anchor, "anchor")
    local x = ({ topleft = 295, top = 0, topright = -295 })[cfg.anchor]
    assert(x, "unknown ui anchor")
    cfg.x = c.x == nil and x or check.number(c.x, "x")
    cfg.y = c.y == nil and -46 or check.number(c.y, "y")
    cfg.width = c.width == nil and 382 or check.number(c.width, "width", 120)
    cfg.scale = c.scale == nil and 1 or check.number(c.scale, "scale", .5, 2)
    cfg.columns = c.columns == nil and 3 or count(c.columns, "columns", 8)
    if c.interval ~= false then
        cfg.interval = c.interval == nil and .25 or check.number(c.interval, "interval", .05)
    end
    if c.open ~= nil then cfg.open = check.type(c.open, "boolean", "open") end
    if c.icon ~= nil then cfg.icon = check.string(c.icon, "icon") end
    if c.group ~= nil then cfg.group = check.id(c.group, "group") end
    if c.wake ~= nil then cfg.wake = check.type(c.wake, "function", "wake") end
    if c.events ~= nil then
        for i, name in ipairs(check.list(c.events, "events")) do
            ctx:claim("ui.event." .. id, check.string(name, "event"))
            cfg.events[i] = name
        end
    end
    if c.pages ~= nil then
        assert(c.rows == nil and c.actions == nil and c.meter == nil and c.list == nil,
            "put rows, actions, meter and list inside pages")
        local n = #check.list(c.pages, "pages")
        assert(n >= 1 and n <= 4, "expected 1 to 4 pages")
        for i, spec in ipairs(c.pages) do cfg.pages[i] = page(ctx, cfg, spec, false) end
    else
        cfg.pages[1] = page(ctx, cfg, c, true)
    end
    return cfg
end
