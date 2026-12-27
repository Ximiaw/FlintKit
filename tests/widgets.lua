-- 仅模拟面板使用的 DST 方法。按文本查找按钮，测试点击是否走真实 RPC 入口。
local function noop() end
return function()
    local ui = { labels = {}, widgets = {} }
    local function widget()
        local w = {
            inst = {}, image = { SetSize = function(self, n) self.width = n end }, SetTint = noop, SetClickable = noop,
            SetTextSize = noop, SetColour = noop, SetTextColour = noop, SetTextDisabledColour = noop,
        }
        ui.widgets[#ui.widgets + 1] = w
        function w:AddChild(child) child.parent = self return child end
        function w:SetPosition(x, y) self.x, self.y = x, y end
        function w:SetSize(width) self.width = width end
        function w:SetText(label) self.text = label ui.labels[label] = self end
        function w:SetString(text) self.text = text end
        function w:Show() self.hidden = false end
        function w:Hide() self.hidden = true end
        function w:Disable() self.disabled = true end
        function w:Enable() self.disabled = false end
        function w:SetOnClick(fn) self.click = fn end
        function w.inst.ListenForEvent(_, name, fn) assert(name == "onremove") w.remove = fn end
        function w.inst.DoPeriodicTask(_, interval, fn)
            w.draw, w.interval = fn, interval
            return { Cancel = function() w.cancelled = true end }
        end
        function w:Kill() self.killed = true self.remove() end
        return w
    end
    ui.require = function(path)
        if path:match("^widgets/") then return widget end
        return require(path)
    end
    ui.controls = function(owner) return { owner = owner, topleft_root = widget() } end
    return ui
end
