-- 有序分节模型。只在露出的窗口内消除，头尾隔着洞口，不跨洞匹配。
local check = require("mdst.check")
local Chain = {}
Chain.__index = Chain

local colors = { "red", "blue", "orange", "yellow", "purple", "green" }
local function phase(left)
    if left <= 50 then return 3 end
    if left <= 100 then return 2 end
    if left <= 150 then return 1 end
    return 0
end

-- 每次抽色都排除会形成初始三连的选项，无须反复重抽。
local function recolor(self)
    for i, part in ipairs(self.parts) do
        local a, b = self.parts[i - 1], self.parts[i - 2]
        local blocked = b and a.gem == b.gem and b.gem
        local pick = self.random(blocked and #colors - 1 or #colors)
        for _, gem in ipairs(colors) do
            if gem ~= blocked then
                pick = pick - 1
                if pick == 0 then
                    part.gem = gem
                    break
                end
            end
        end
    end
end

function Chain.new(random)
    local self = setmetatable({ parts = {}, phase = 0, random = random or math.random }, Chain)
    for i = 1, 200 do self.parts[i] = { hp = 500 } end
    recolor(self)
    return self
end

local function snapshot(parts)
    local result = {}
    for i, part in ipairs(parts) do result[i] = { hp = part.hp, gem = part.gem } end
    return result
end

function Chain:save()
    return { parts = snapshot(self.parts) }
end

function Chain.load(data, random)
    local parts = check.list(data.parts, "parts")
    assert(#parts <= 200, "too many parts")
    local valid = {}
    for _, gem in ipairs(colors) do valid[gem] = true end
    for _, part in ipairs(parts) do
        assert(valid[part.gem], "invalid gem")
        assert(check.number(part.hp, "hp", 0, 500) > 0, "dead part in save")
    end
    return setmetatable({
        parts = snapshot(parts), phase = phase(#parts), random = random or math.random,
    }, Chain)
end

local function match(parts)
    local start = 1
    local n = math.min(#parts, 20)
    while start <= n do
        local last = start
        while last < n and parts[last + 1].gem == parts[start].gem do last = last + 1 end
        if last - start >= 2 then return start, last end
        start = last + 1
    end
end

-- Preview the same refill as kill, including the first hidden gem. No RNG or HP changes.
function Chain:moves()
    local window, moves = {}, {}
    for i = 1, math.min(21, #self.parts) do window[i] = self.parts[i] end
    for i = 1, math.min(20, #window) do
        local part = table.remove(window, i)
        if match(window) then moves[#moves + 1] = i end
        table.insert(window, i, part)
    end
    return moves
end

function Chain:kill(index)
    local parts = self.parts
    local before = #parts
    check.number(index, "index", 1, math.min(20, before))
    assert(index % 1 == 0, "index must be an integer")
    local matches = {}
    table.remove(parts, index)
    while true do
        local first, last = match(parts)
        if not first then break end
        matches[#matches + 1] = { gem = parts[first].gem, count = last - first + 1 }
        for i = last, first, -1 do table.remove(parts, i) end
    end
    local previous = self.phase
    self.phase = phase(#parts)
    local changed = self.phase ~= previous and #parts > 0
    if changed then recolor(self) end
    return { removed = before - #parts, matches = matches, phase_changed = changed, won = #parts == 0 }
end

function Chain:layout()
    local n = math.min(20, #self.parts)
    local layout = {}
    for side = 1, 4 do
        local count = math.floor(n / 4) + (side <= n % 4 and 1 or 0)
        for slot = 1, count do
            layout[#layout + 1] = { side = side, slot = slot }
        end
    end
    return layout
end

function Chain:attacks()
    local sides = { {}, {}, {}, {} }
    for i, position in ipairs(self:layout()) do
        local side = sides[position.side]
        side[#side + 1] = i
    end
    local selected = {}
    local first = self.phase < 2 and self.random(2) or 1
    for i = first, 4, self.phase < 2 and 2 or 1 do
        local side = sides[i]
        for _ = 1, math.min(#side, self.phase == 3 and 2 or 1) do
            selected[#selected + 1] = table.remove(side, self.random(#side))
        end
    end
    return selected
end

return Chain
