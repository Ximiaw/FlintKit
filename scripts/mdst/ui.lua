-- 控件在 HUD 构造时才加载。每个 controls 有独立的面板、刷新任务和按钮。
local check = require("mdst.check")
local UI, Panel = {}, {}
Panel.__index = Panel

local function options(ctx, c)
    local id = check.id(c.id, "ui.id")
    ctx:claim("ui", id)
    local cfg = { id = id, title = check.string(c.title, "ui.title"), actions = {}, rows = {} }
    for k, value in pairs({ x = 295, y = -46, width = 382, columns = 3, interval = .25 }) do
        cfg[k] = c[k] == nil and value or check.number(c[k], k)
    end
    check.number(cfg.width, "width", 120)
    check.number(cfg.interval, "interval", .05)
    assert(cfg.columns >= 1 and cfg.columns % 1 == 0 and cfg.columns <= 8, "invalid columns")
    if c.open ~= nil then cfg.open = check.type(c.open, "boolean", "open") end
    if c.meter ~= nil then cfg.meter = check.type(c.meter, "function", "meter") end
    if c.rows ~= nil then
        for i, fn in ipairs(check.list(c.rows, "rows")) do cfg.rows[i] = check.type(fn, "function", "row") end
    end
    if c.actions ~= nil then
        for i, spec in ipairs(check.list(c.actions, "actions")) do
            ctx:claim("ui.action." .. id, check.id(spec.id, "action.id"))
            local action = { id = spec.id, label = check.string(spec.label, "label"),
                click = check.type(spec.click, "function", "click") }
            if spec.enabled ~= nil then action.enabled = check.type(spec.enabled, "function", "enabled") end
            cfg.actions[i] = action
        end
    end
    assert(#cfg.rows + #cfg.actions > 0 or cfg.meter, "empty panel")
    return cfg
end

local function plate(ctx, parent, x, y, width, height, r, g, b, a)
    local Image = ctx:module("widgets/image")
    local image = parent:AddChild(Image("images/global.xml", "square.tex"))
    image:SetSize(width, height)
    image:SetTint(r, g, b, a)
    image:SetPosition(x, y)
    image:SetClickable(false)
    return image
end

local function button(ctx, parent, label, x, y, width, fn)
    local Button = ctx:module("widgets/textbutton")
    local widget = parent:AddChild(Button())
    widget:SetTextSize(22)
    widget:SetText(label)
    widget:SetPosition(x, y)
    widget:SetTextColour(.99, .85, .57, 1)
    widget:SetTextDisabledColour(.58, .66, .68, 1)
    widget.image:SetSize(width, 31)
    widget:SetOnClick(fn)
    return widget
end

function Panel:refresh()
    if self.closed or not self.open then return end
    local p, cfg = self.controls.owner, self.cfg
    if not p or not p:IsValid() then return end
    for i, row in ipairs(cfg.rows) do
        local text = tostring(row(p) or "")
        if self.last[i] ~= text then
            self.rows[i]:SetString(text)
            self.last[i] = text
        end
    end
    if cfg.meter then
        local current, max = cfg.meter(p)
        local ratio = max and max > 0 and math.min(1, math.max(0, current / max)) or 0
        if ratio ~= self.ratio then
            local width = cfg.width - 28
            self.fill:SetSize(math.max(1, width * ratio), 5)
            self.fill:SetPosition(width * (ratio - 1) / 2, self.bar_y)
            if ratio > 0 then self.fill:Show() else self.fill:Hide() end
            self.ratio = ratio
        end
    end
    for _, action in ipairs(cfg.actions) do
        local enabled = not action.enabled or not not action.enabled(p)
        if self.enabled[action.id] ~= enabled then
            local btn = self.buttons[action.id]
            if enabled then btn:Enable() else btn:Disable() end
            self.enabled[action.id] = enabled
        end
    end
end

function Panel:set_open(open)
    if self.closed then return end
    self.open = check.type(open, "boolean", "open")
    if open then self.body:Show() else self.body:Hide() end
    self.title:SetText(self.cfg.title .. (open and "   −" or "   +"))
    self.title.image:SetSize(self.cfg.width, 32)
    self:refresh()
end

function Panel:toggle() self:set_open(not self.open) end

function Panel:press(id)
    if self.closed or not self.open then return false end
    local p = self.controls.owner
    if not p or not p:IsValid() then return false end
    for _, action in ipairs(self.cfg.actions) do
        if action.id == id and (not action.enabled or action.enabled(p)) then
            action.click(p, self)
            return true
        end
    end
    return false
end

local function release(panel)
    if panel.closed then return end
    panel.closed = true
    panel.registry[panel.cfg.id] = nil
    panel.task:Cancel()
end

function Panel:destroy()
    if self.closed then return end
    release(self)
    self.root:Kill()
end

local function build(ctx, cfg, controls, registry)
    local Widget = ctx:module("widgets/widget")
    local root = controls.topleft_root:AddChild(Widget(cfg.id))
    root:SetPosition(cfg.x, cfg.y)
    local self = setmetatable({
        controls = controls, root = root, cfg = cfg, registry = registry,
        last = {}, rows = {}, buttons = {}, enabled = {},
    }, Panel)
    registry[cfg.id] = self
    local w = cfg.width
    plate(ctx, root, 0, 0, w, 34, .09, .21, .23, .96)
    self.title = button(ctx, root, cfg.title, 0, 0, w, function() self:toggle() end)
    local body = root:AddChild(Widget(cfg.id .. "_body"))
    self.body = body
    local height = 16 + 26 * #cfg.rows + (cfg.meter and 14 or 0) + math.ceil(#cfg.actions / cfg.columns) * 36
    plate(ctx, body, 0, -17 - height / 2, w, height, .028, .052, .072, .90)
    for i = 1, #cfg.rows do
        local Text = ctx:module("widgets/text")
        local line = body:AddChild(Text(ctx:need("BODYTEXTFONT"), 21))
        line:SetPosition(0, -11 - 26 * i)
        line:SetColour(.88, .94, .92, 1)
        line:SetClickable(false)
        self.rows[i] = line
    end
    local y = -25 - 26 * #cfg.rows
    if cfg.meter then
        self.bar_y = y - 6
        plate(ctx, body, 0, y - 6, w - 28, 5, .16, .24, .29, 1)
        self.fill = plate(ctx, body, 0, y - 6, 1, 5, .25, .81, .69, 1)
        y = y - 14
    end
    local cell = (w - 18) / cfg.columns
    for i, action in ipairs(cfg.actions) do
        local id = action.id
        local x = ((i - 1) % cfg.columns + .5 - cfg.columns / 2) * cell
        local size = cell - 5
        if i == #cfg.actions and (i - 1) % cfg.columns == 0 then x, size = 0, w - 23 end
        local row = y - 18 - 36 * math.floor((i - 1) / cfg.columns)
        plate(ctx, body, x, row, size, 31, .12, .20, .24, .98)
        self.buttons[id] = button(ctx, body, action.label, x, row, size, function() self:press(id) end)
    end
    self.task = root.inst:DoPeriodicTask(cfg.interval, function() self:refresh() end)
    root.inst:ListenForEvent("onremove", function() release(self) end)
    self:set_open(cfg.open ~= false)
end

function UI.adapter()
    local panels = setmetatable({}, { __mode = "kv" })
    local adapter = {}
    function adapter.find(_, controls, id) return panels[controls] and panels[controls][id] end
    function adapter.prepare(ctx, c)
        local cfg = options(ctx, c)
        local install = ctx:api("AddClassPostConstruct")
        return function()
            install("widgets/controls", function(controls)
                local registry = panels[controls] or {}
                panels[controls] = registry
                if not registry[cfg.id] then build(ctx, cfg, controls, registry) end
            end)
        end
    end
    return adapter
end

return UI
