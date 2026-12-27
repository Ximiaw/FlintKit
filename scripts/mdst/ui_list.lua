-- 固定数量的按钮代表当前页。只缓存可见项的标识、版本和文字，避免保留调用方的整个列表。
local check = require("mdst.check")
local List = {}

local function read(view, player, panel)
    local data, revision = view.spec.list.items(player, panel)
    if revision ~= nil then
        if type(revision) == "number" then check.number(revision, "list.revision")
        else check.string(revision, "list.revision") end
    end
    local seen, chosen = {}
    for i, item in ipairs(check.list(data, "list.items")) do
        check.type(item, "table", "list.item")
        if type(item.id) == "number" then check.number(item.id, "item.id") else check.string(item.id, "item.id") end
        assert(not seen[item.id], "duplicate list item " .. item.id)
        seen[item.id] = true
        check.string(item.label, "item.label")
        if item.enabled ~= nil then check.type(item.enabled, "boolean", "item.enabled") end
        if item.hint ~= nil then check.string(item.hint, "item.hint") end
        if item.id == view.selected then chosen = i end
    end
    return data, revision, chosen
end

local function enabled(btn, allow)
    if allow then btn:Enable() else btn:Disable() end
end

local function render(slot, item, index, selected)
    if not item then
        if not slot.hidden then slot.btn:Hide() end
        slot.hidden = true
        slot.index, slot.id, slot.hint = nil, nil, nil
        return
    end
    if slot.hidden then slot.btn:Show() end
    slot.hidden = false
    if slot.label ~= item.label then
        slot.label = item.label
        slot.btn:SetText(item.label)
    end
    local allow = item.enabled ~= false
    if slot.enabled ~= allow then
        slot.enabled = allow
        enabled(slot.btn, allow)
    end
    if slot.selected ~= selected then
        slot.selected = selected
        if selected then slot.mark:Show() else slot.mark:Hide() end
    end
    slot.id, slot.index, slot.hint = item.id, index, item.hint
end

function List.refresh(view, player, panel)
    local data, revision, chosen = read(view, player, panel)
    local size = view.spec.list.size
    if revision ~= view.revision then
        view.number, view.selected, chosen = 1, nil, nil
    end
    local total = math.max(1, math.ceil(#data / size))
    local page = math.min(view.number, total)
    if view.page ~= page or view.total ~= total then
        enabled(view.prev, page > 1)
        enabled(view.next, page < total)
        view.counter:SetString(page .. " / " .. total)
        if total > 1 then view.nav:Show() else view.nav:Hide() end
    end
    if view.count ~= #data then
        if view.fit then view.fit(#data) end
        if #data == 0 then view.empty:Show() else view.empty:Hide() end
    end
    view.number, view.page, view.total, view.count = page, page, total, #data
    view.revision, view.chosen = revision, chosen
    if not chosen then view.selected = nil end
    for i, slot in ipairs(view.slots) do
        local index = (page - 1) * size + i
        render(slot, data[index], index, chosen == index)
        if panel.hover == slot then panel:hint(slot) end
    end
end

-- 玩家可能在两次刷新之间按下旧按钮。重新读取数据，校验绝对序号、文本、版本及可用性。
function List.choice(view, player, panel, index)
    if not view.page or type(index) ~= "number" then return end
    local spec = view.spec.list
    local slot = view.slots[index - (view.page - 1) * spec.size]
    if not slot or not slot.enabled or slot.index ~= index then return end
    local id, label, token = slot.id, slot.label, view.revision
    local function current()
        local data, revision = read(view, player, panel)
        local item = data[index]
        if item and item.id == id and item.label == label and item.enabled ~= false and revision == token then
            return item
        end
    end
    local function message(item)
        if type(spec.confirm) ~= "function" then return spec.confirm end
        return check.string(spec.confirm(player, item, index, panel), "list.confirm")
    end
    local item = current()
    if not item then return end
    local prompt = message(item)
    local function commit()
        local latest = item
        if prompt then
            latest = current()
            if not latest or message(latest) ~= prompt then return false end
        end
        view.selected, view.chosen = id, index
        spec.choose(player, latest, index, panel, token)
        return true
    end
    return commit, prompt
end

return List
