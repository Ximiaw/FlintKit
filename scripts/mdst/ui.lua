-- 每套 HUD 单独持有控件。预检不加载 widgets，也不依赖专服没有的字体。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id title icon x y width columns interval open pages rows actions meter",
    { page = "pages", row = "rows", action = "actions" }
)
local UI, Panel = {}, {}
Panel.__index = Panel

local function columns(n)
    check.number(n, "columns", 1, 8)
    assert(n % 1 == 0, "invalid columns")
    return n
end

local function page(ctx, cfg, spec, single)
    local id = single and cfg.id or check.id(spec.id, "page.id")
    ctx:claim("ui.page." .. cfg.id, id)
    local c = { id = id, title = check.string(spec.title, "title"), actions = {}, rows = {}, columns = cfg.columns }
    if spec.icon ~= nil then c.icon = check.string(spec.icon, "icon") end
    if spec.columns ~= nil then c.columns = columns(spec.columns) end
    if spec.meter ~= nil then c.meter = check.type(spec.meter, "function", "meter") end
    if spec.rows ~= nil then
        for i, fn in ipairs(check.list(spec.rows, "rows")) do c.rows[i] = check.type(fn, "function", "row") end
    end
    if spec.actions ~= nil then
        for i, item in ipairs(check.list(spec.actions, "actions")) do
            ctx:claim("ui.action." .. cfg.id, check.id(item.id, "action.id"))
            local a = { id = item.id, click = check.type(item.click, "function", "click"), label = item.label }
            if type(a.label) ~= "function" then check.string(a.label, "label") end
            if item.enabled ~= nil then a.enabled = check.type(item.enabled, "function", "enabled") end
            c.actions[i] = a
        end
    end
    assert(#c.rows + #c.actions > 0 or c.meter, "empty panel")
    return c
end

local function options(ctx, c)
    local id = check.id(c.id, "ui.id")
    ctx:claim("ui", id)
    local cfg = { id = id, title = check.string(c.title, "ui.title"), pages = {} }
    for k, value in pairs({ x = 295, y = -46, width = 382, columns = 3, interval = .25 }) do
        cfg[k] = c[k] == nil and value or check.number(c[k], k)
    end
    check.number(cfg.width, "width", 120)
    check.number(cfg.interval, "interval", .05)
    columns(cfg.columns)
    if c.open ~= nil then cfg.open = check.type(c.open, "boolean", "open") end
    if c.icon ~= nil then cfg.icon = check.string(c.icon, "icon") end
    if c.pages ~= nil then
        assert(c.rows == nil and c.actions == nil and c.meter == nil, "put rows, actions and meter inside pages")
        local n = #check.list(c.pages, "pages")
        assert(n >= 1 and n <= 4, "expected 1 to 4 pages")
        for i, spec in ipairs(c.pages) do cfg.pages[i] = page(ctx, cfg, spec, false) end
    else
        cfg.pages[1] = page(ctx, cfg, c, true)
    end
    return cfg
end

local function meter(self, player, spec)
    local current, max = spec.meter(player)
    local ratio = max and max > 0 and math.min(1, math.max(0, current / max)) or 0
    if ratio == self.ratio then return end
    local width = self.cfg.width - 28
    self.fill:SetSize(math.max(1, width * ratio), 5)
    self.fill:SetPosition(width * (ratio - 1) / 2, self.bar_y)
    if ratio > 0 then self.fill:Show() else self.fill:Hide() end
    self.ratio = ratio
end

function Panel:refresh()
    if self.closed or not self.open then return end
    local p, spec = self.controls.owner, self.current
    if not p or not p:IsValid() then return end
    for i, row in ipairs(spec.rows) do
        local text = tostring(row(p, self) or "")
        if self.last[i] ~= text then
            self.rows[i]:SetString(text)
            self.last[i] = text
        end
    end
    if spec.meter then meter(self, p, spec) end
    for _, a in ipairs(spec.actions) do
        local btn = self.buttons[a.id]
        if type(a.label) == "function" then
            local label = a.label(p)
            if label ~= self.labels[a.id] then
                btn:SetText(label)
                self.labels[a.id] = label
            end
        end
        local enabled = not a.enabled or not not a.enabled(p)
        if self.enabled[a.id] ~= enabled then
            if enabled then btn:Enable() else btn:Disable() end
            self.enabled[a.id] = enabled
        end
    end
end

function Panel:select(id)
    if self.closed or not self.views[id] then return false end
    local view = self.views[id]
    for name, other in pairs(self.views) do
        if name == id then other.root:Show() else other.root:Hide() end
        if other.tab then other.tab(name == id) end
    end
    self.current, self.rows, self.last = view.spec, view.rows, {}
    self.fill, self.bar_y, self.ratio = view.fill, view.bar_y, nil
    self:refresh()
    return true
end

function Panel:set_open(open)
    if self.closed then return end
    self.open = check.type(open, "boolean", "open")
    if open then self.body:Show() else self.body:Hide() end
    self:refresh()
end

function Panel:toggle() self:set_open(not self.open) end

function Panel:press(id)
    if self.closed or not self.open then return false end
    local p = self.controls.owner
    if not p or not p:IsValid() then return false end
    for _, action in ipairs(self.current.actions) do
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
        views = {}, buttons = {}, enabled = {}, labels = {},
    }, Panel)
    require("mdst.ui_native")(ctx, self)
    self:select(cfg.pages[1].id)
    self.task = root.inst:DoPeriodicTask(cfg.interval, function() self:refresh() end)
    root.inst:ListenForEvent("onremove", function() release(self) end)
    registry[cfg.id] = self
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
    adapter.methods = methods
    return adapter
end

return UI
