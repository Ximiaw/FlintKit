-- 组目录只放在当前 Controls。不同模组可约定同名组，在同一 HUD 上互斥展开。
local Group = {}

local function layout(group)
    local placed = {}
    for _, panel in ipairs(group) do
        local c = panel.cfg
        local x = c.icon and 30 - c.width / 2 or 0
        local y = c.y
        local width = c.icon and 62 or math.min(c.width, 182)
        local half = (width / 2 + 3) * c.scale
        local center = c.x + x * c.scale
        local dh = 34 * c.scale
        local direction = c.anchor == "topright" and -1 or 1
        local conflict, edge = false, -math.huge
        for _, rect in ipairs(placed) do
            if rect.anchor == c.anchor and math.abs(y - rect.y) < dh + rect.dh then
                if math.abs(center - rect.x) < half + rect.half then conflict = true end
                edge = math.max(edge, direction * rect.x + rect.half)
            end
        end
        if conflict then center = direction * (edge + half) end
        panel.title:SetPosition((center - c.x) / c.scale, 0)
        placed[#placed + 1] = { anchor = c.anchor, x = center, y = y, half = half, dh = dh }
    end
end

function Group.attach(panel)
    local controls, id = panel.controls, panel.cfg.group
    if not id then return end
    controls._flint_ui_groups = controls._flint_ui_groups or {}
    local group = controls._flint_ui_groups[id] or {}
    controls._flint_ui_groups[id] = group
    group[#group + 1] = panel
    panel.group = group
    layout(group)
end

function Group.activate(panel)
    if not panel.group then return end
    for _, other in ipairs(panel.group) do
        if other ~= panel and other.open then other:set_open(false) end
    end
end

function Group.detach(panel)
    local group = panel.group
    if not group then return end
    panel.group = nil
    for i, member in ipairs(group) do
        if member == panel then table.remove(group, i) break end
    end
    if #group > 0 then
        layout(group)
    else
        local groups = panel.controls._flint_ui_groups
        groups[panel.cfg.group] = nil
        if not next(groups) then panel.controls._flint_ui_groups = nil end
    end
end

return Group
