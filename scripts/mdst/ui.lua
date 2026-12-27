-- 每套 HUD 单独持有控件。预检不加载 widgets，也不依赖专服没有的字体。
local check = require("mdst.check")
local options = require("mdst.ui_config")
local List = require("mdst.ui_list")
local Group = require("mdst.ui_group")
local methods = require("mdst.methods")(
    "id title icon x y width columns interval open pages rows actions meter list group scale anchor wake events",
    { page = "pages", row = "rows", action = "actions", event = "events" }
)
local UI, Panel = {}, {}
Panel.__index = Panel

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

local function value(text, p, panel, field)
    if type(text) == "function" then return check.string(text(p, panel), field) end
    return text
end

local function dismiss(self)
    if not self.pending then return end
    self.pending = nil
    self.dialog:Hide()
    self.content:Show()
end

function Panel:hint(source)
    if self.closed then return end
    self.hover = source
    local footer = self.view and self.view.footer
    if not footer then return end
    local text = ""
    if source and self.owner and self.owner:IsValid() then
        text = value(source.hint, self.owner, self, "hint") or ""
    end
    if self.hint_text ~= text then
        footer:SetTruncatedString(text, self.cfg.width - 16, 120, true)
        self.hint_text = text
    end
end

local function bind(self, owner)
    if self.owner == owner then return end
    local inst = self.root.inst
    for _, name in ipairs(self.cfg.events) do
        if self.owner then inst:RemoveEventCallback(name, self.draw, self.owner) end
        if owner then inst:ListenForEvent(name, self.draw, owner) end
    end
    self.owner, self.wake_key = owner, nil
    dismiss(self)
    self:hint(nil)
    for _, view in pairs(self.views) do
        view.number, view.selected, view.chosen = 1, nil, nil
    end
end

local function refresh_action(self, a, p)
    local btn = self.buttons[a.id]
    if type(a.label) == "function" then
        local label = value(a.label, p, self, "label")
        if label ~= self.labels[a.id] then
            btn:SetText(label)
            self.labels[a.id] = label
        end
    end
    local enabled = not a.enabled or not not a.enabled(p, self)
    if self.enabled[a.id] ~= enabled then
        if enabled then btn:Enable() else btn:Disable() end
        self.enabled[a.id] = enabled
    end
    if self.hover == a then self:hint(a) end
end

function Panel:refresh()
    if self.closed then return end
    local p, spec = self.controls.owner, self.current
    if not p or not p:IsValid() then
        bind(self, nil)
        if self.open then self.body:Hide() end
        return
    end
    if not self.owner and self.open then self.body:Show() end
    bind(self, p)
    if self.cfg.wake then
        local key = self.cfg.wake(p, self)
        if key ~= self.wake_key then
            self.wake_key = key
            dismiss(self)
            if key ~= nil then
                if type(key) == "number" then check.number(key, "wake") else check.string(key, "wake") end
                self.open = true
                Group.activate(self)
                self.body:Show()
            end
        end
    end
    if not self.open then return end
    for i, row in ipairs(spec.rows) do
        local text = tostring(row(p, self) or "")
        if self.last[i] ~= text then
            self.rows[i]:SetString(text)
            self.last[i] = text
        end
    end
    if spec.meter then meter(self, p, spec) end
    if spec.list then List.refresh(self.view, p, self) end
    for _, a in ipairs(spec.actions) do refresh_action(self, a, p) end
end

function Panel:select(id)
    if self.closed or not self.views[id] then return false end
    dismiss(self)
    self:hint(nil)
    local view = self.views[id]
    for name, other in pairs(self.views) do
        if name == id then other.root:Show() else other.root:Hide() end
        if other.tab then other.tab(name == id) end
    end
    self.view, self.current, self.rows, self.last = view, view.spec, view.rows, {}
    self.fill, self.bar_y, self.ratio = view.fill, view.bar_y, nil
    self.hint_text = nil
    self:hint(nil)
    if self.open then self:refresh() end
    return true
end

function Panel:set_open(open)
    if self.closed then return end
    self.open = check.type(open, "boolean", "open")
    if open then
        Group.activate(self)
        self.body:Show()
        self:refresh()
    else
        dismiss(self)
        self:hint(nil)
        self.body:Hide()
    end
end

function Panel:toggle() self:set_open(not self.open) end

local function interactive(self)
    local p = self.owner
    return not self.closed and self.open and not self.pending and p and p == self.controls.owner and p:IsValid()
end

local function request(self, commit, prompt)
    if not commit then self:refresh() return false end
    if not prompt then
        local ok = commit()
        self:refresh()
        return ok
    end
    self.pending = commit
    self:hint(nil)
    self.message:SetTruncatedString(prompt, self.cfg.width - 16, 120, true)
    self.content:Hide()
    self.dialog:Show()
    return true
end

function Panel:confirm(yes)
    if not self.pending or type(yes) ~= "boolean" then return false end
    local commit = self.pending
    dismiss(self)
    if not interactive(self) then return false end
    local ok = not yes or commit()
    self:refresh()
    return ok
end

function Panel:press(id)
    if not interactive(self) then return false end
    local p = self.owner
    for _, a in ipairs(self.current.actions) do
        if a.id == id and (not a.enabled or a.enabled(p, self)) then
            local label = self.labels[id]
            local prompt = value(a.confirm, p, self, "confirm")
            return request(self, function()
                if a.enabled and not a.enabled(p, self) then return false end
                if label and label ~= value(a.label, p, self, "label") then return false end
                if prompt ~= value(a.confirm, p, self, "confirm") then return false end
                a.click(p, self)
                return true
            end, prompt)
        end
    end
    return false
end

function Panel:choose(index)
    if not interactive(self) or not self.current.list then return false end
    return request(self, List.choice(self.view, self.owner, self, index))
end

function Panel:selection()
    if not self.closed then return self.view.selected, self.view.chosen end
end

function Panel:pagination()
    if not self.closed then return self.view.page, self.view.total, self.view.count end
end

function Panel:paginate(page)
    if not interactive(self) or not self.view.total or type(page) ~= "number"
        or page % 1 ~= 0 or page < 1 or page > self.view.total then return false end
    self.view.number = page
    self:hint(nil)
    self:refresh()
    return self.view.page == page
end

local function release(panel)
    if panel.closed then return end
    panel.closed, panel.open, panel.pending = true, false, nil
    panel.registry[panel.cfg.id] = nil
    bind(panel, nil)
    Group.detach(panel)
    if panel.task then panel.task:Cancel() end
end

function Panel:destroy()
    if self.closed then return end
    release(self)
    self.root:Kill()
end

local function build(ctx, cfg, controls, registry)
    local Widget = ctx:module("widgets/widget")
    local root = controls[cfg.anchor .. "_root"]:AddChild(Widget(cfg.id))
    root:SetPosition(cfg.x, cfg.y)
    root:SetScale(cfg.scale)
    local self = setmetatable({
        controls = controls, root = root, cfg = cfg, registry = registry,
        views = {}, buttons = {}, enabled = {}, labels = {},
    }, Panel)
    require("mdst.ui_native")(ctx, self)
    self:select(cfg.pages[1].id)
    self.draw = function() self:refresh() end
    if cfg.interval then self.task = root.inst:DoPeriodicTask(cfg.interval, self.draw) end
    root.inst:ListenForEvent("onremove", function() release(self) end)
    registry[cfg.id] = self
    Group.attach(self)
    self:set_open(cfg.open ~= false)
    if not self.open then self:refresh() end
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
