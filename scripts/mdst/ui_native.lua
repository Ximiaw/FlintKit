-- 使用游戏自身的九宫格窗框、HUD 图集和按钮状态。所有尺寸均为 HUD 坐标。
local hud = "images/hud.xml"
local redux = "images/global_redux.xml"

local function picture(ctx, parent, atlas, tex, x, y, w, h)
    local Image = ctx:module("widgets/image")
    local image = parent:AddChild(Image(atlas, tex))
    image:SetSize(w, h)
    image:SetPosition(x, y)
    image:SetClickable(false)
    return image
end

local function button(templates, parent, label, x, y, width, height, fn)
    local btn = parent:AddChild(templates.StandardButton(fn, label, { width, height }))
    btn:SetPosition(x, y)
    btn:SetTextSize(23)
    btn.scale_on_focus = false
    return btn
end

local function launcher(ctx, templates, panel)
    local c, root = panel.cfg, panel.root
    local toggle = function() panel:toggle() end
    if not c.icon then return button(templates, root, c.title, 0, 0, math.min(c.width, 182), 44, toggle) end
    local ImageButton = ctx:module("widgets/imagebutton")
    local btn = root:AddChild(ImageButton(hud, "inv_slot.tex"))
    btn:ForceImageSize(62, 62)
    btn:SetPosition(30 - c.width / 2, 0)
    picture(ctx, btn, hud, c.icon, 0, 0, 54, 54)
    btn:SetHoverText(c.title)
    btn:SetOnClick(toggle)
    return btn
end

local function tab(ctx, panel, spec, i, y)
    local Button = ctx:module("widgets/textbutton")
    local width = panel.cfg.width / #panel.cfg.pages
    local btn = panel.body:AddChild(Button())
    local x = (i - .5 - #panel.cfg.pages / 2) * width
    btn:SetPosition(x + (spec.icon and 17 or 0), y)
    btn:SetTextSize(23)
    btn:SetText(spec.title)
    btn.image:SetSize(width - 8, 42)
    if spec.icon then btn.image:SetPosition(-17, 0) end
    if spec.icon then picture(ctx, btn, hud, spec.icon, -46, 0, 35, 35) end
    btn:SetOnClick(function() panel:select(spec.id) end)
    local mark = picture(ctx, panel.body, redux, "list_divider_bottom_1.tex", x, y - 21, width - 10, 5)
    return function(selected)
        if selected then
            btn:SetTextColour(1, .86, .49, 1)
            mark:Show()
        else
            btn:SetTextColour(.73, .68, .56, 1)
            mark:Hide()
        end
    end
end

local function create_page(ctx, templates, panel, spec, index, top)
    local Widget = ctx:module("widgets/widget")
    local view = { root = panel.body:AddChild(Widget(spec.id)), rows = {}, spec = spec }
    panel.views[spec.id] = view
    if #panel.cfg.pages > 1 then
        view.tab = tab(ctx, panel, spec, index, top - 23)
        top = top - 57
    end
    local width = panel.cfg.width
    for i = 1, #spec.rows do
        local Text = ctx:module("widgets/text")
        local line = view.root:AddChild(Text(ctx:need("BODYTEXTFONT"), i == 1 and 24 or 21))
        line:SetPosition(0, top - 15)
        if i == 1 then line:SetColour(1, .89, .67, 1) else line:SetColour(.88, .84, .76, 1) end
        line:SetClickable(false)
        view.rows[i] = line
        top = top - 28
    end
    if spec.meter then
        local atlas = "images/global.xml"
        view.bar_y = top - 9
        picture(ctx, view.root, atlas, "square.tex", 0, view.bar_y, width - 28, 5):SetTint(.28, .2, .12, 1)
        view.fill = picture(ctx, view.root, atlas, "square.tex", 0, view.bar_y, 1, 5)
        view.fill:SetTint(.92, .66, .28, 1)
        top = top - 18
    end
    for i, a in ipairs(spec.actions) do
        local id = a.id
        local col = (i - 1) % spec.columns
        local count = math.min(spec.columns, #spec.actions - i + col + 1)
        local cell = width / count
        local x = (col + .5 - count / 2) * cell
        local y = top - 33 - 46 * math.floor((i - 1) / spec.columns)
        local label = type(a.label) == "string" and a.label or " "
        panel.buttons[id] = button(templates, view.root, label, x, y, cell - 4, 44, function() panel:press(id) end)
    end
end

return function(ctx, panel)
    local templates = ctx:module("widgets/redux/templates")
    local Widget, ImageButton = ctx:module("widgets/widget"), ctx:module("widgets/imagebutton")
    local c = panel.cfg
    panel.title = launcher(ctx, templates, panel)
    local body = panel.root:AddChild(Widget(c.id .. "_body"))
    panel.body = body
    local height = 0
    for _, spec in ipairs(c.pages) do
        local h = #spec.rows * 28 + (spec.meter and 18 or 0) + math.ceil(#spec.actions / spec.columns) * 46
        height = math.max(height, h)
    end
    height = height + (#c.pages > 1 and 57 or 0) + 40
    -- NineSlice:SetScale 只缩放边角，整体缩放必须交给外层 Widget。
    local top, scale = -100, .76
    local frame = body:AddChild(Widget(c.id .. "_frame"))
    frame:SetScale(scale)
    frame:SetPosition(0, top - height / 2 + 9)
    local window = frame:AddChild(templates.CurlyWindow((c.width - 32) / scale, (height - 26) / scale, c.title))
    window.title:SetSize(56)
    window.title:SetRegionSize(600, 74)
    window:SetTint(1, 1, 1, .94)
    local close = body:AddChild(ImageButton(redux, "close.tex"))
    close:ForceImageSize(30, 30)
    close:SetPosition(c.width / 2 - 8, top + 4)
    close:SetOnClick(function() panel:set_open(false) end)
    for i, spec in ipairs(c.pages) do create_page(ctx, templates, panel, spec, i, top - 10) end
end
