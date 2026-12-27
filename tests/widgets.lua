-- 仅模拟面板使用的 DST 方法。按文本查找按钮，测试点击是否走真实 RPC 入口。
local function noop() end
return function()
    local ui = { labels = {}, widgets = {} }
    local function widget()
        local w = {
            inst = {}, events = {}, image = { SetSize = function(self, n) self.width = n end, SetPosition = noop },
            SetTint = noop, SetClickable = noop, SetRegionSize = noop,
            SetTextSize = noop, SetColour = noop, SetTextColour = noop, SetTextDisabledColour = noop,
        }
        ui.widgets[#ui.widgets + 1] = w
        function w:AddChild(child) child.parent = self return child end
        function w:SetPosition(x, y) self.x, self.y = x, y end
        function w:SetSize(width) self.width = width end
        function w:SetText(label)
            if self.text and ui.labels[self.text] == self then ui.labels[self.text] = nil end
            self.text = label
            ui.labels[label] = self
        end
        function w:SetHoverText(label) ui.labels[label] = self end
        function w:ForceImageSize(width, height) self.image:SetSize(width, height) end
        function w:SetOnGainFocus(fn) self.focus = fn end
        function w:SetOnLoseFocus(fn) self.blur = fn end
        function w:SetScale(n) self.scale = n end
        function w:SetString(text) self.text = text end
        function w:Show() self.hidden = false end
        function w:Hide() self.hidden = true end
        function w:Disable() self.disabled = true end
        function w:Enable() self.disabled = false end
        function w:SetOnClick(fn) self.click = fn end
        w.SetTruncatedString = w.SetString
        function w.inst.ListenForEvent(_, name, fn, source)
            if not source then assert(name == "onremove") w.remove = fn return end
            assert(not w.events[name])
            w.events[name] = { fn = fn, source = source }
        end
        function w.inst.RemoveEventCallback(_, name, fn, source)
            assert(w.events[name].source == source and w.events[name].fn == fn)
            w.events[name] = nil
        end
        function w.inst.DoPeriodicTask(_, interval, fn)
            w.draw, w.interval = fn, interval
            return { Cancel = function() w.cancelled = true end }
        end
        function w:Kill() self.killed = true self.remove() end
        return w
    end
    ui.require = function(path)
        if path == "widgets/redux/templates" then
            return {
                StandardButton = function(fn, label, size)
                    local btn = widget()
                    btn:SetOnClick(fn)
                    btn:SetText(label)
                    btn.image:SetSize(size[1], size[2])
                    return btn
                end,
                CurlyWindow = function()
                    local window = widget()
                    window.title = widget()
                    return window
                end,
            }
        end
        if path:match("^widgets/") then return widget end
        return require(path)
    end
    ui.controls = function(owner)
        return { owner = owner, topleft_root = widget(), top_root = widget(), topright_root = widget() }
    end
    return ui
end
