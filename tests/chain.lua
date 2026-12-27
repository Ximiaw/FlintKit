local kit = require("tests.kit")
local test = require("tests.test")
local Chain = kit("chain")

local function pattern(n)
    local parts = {}
    for i = 1, n do parts[i] = { hp = 500, gem = i % 2 == 0 and "red" or "green" } end
    return Chain.load({ parts = parts })
end

test("chain: 200 independent segments and no initial match", function()
    local chain = Chain.new(function() return 1 end)
    assert(#chain.parts == 200 and #chain:layout() == 20)
    for i, part in ipairs(chain.parts) do
        assert(part.hp == 500)
        if i > 2 and chain.parts[i-1].gem == part.gem then assert(chain.parts[i-2].gem ~= part.gem) end
    end
    test.raises("index", function() chain:kill(21) end)
    test.raises("index", function() chain:kill(1.5) end)
    assert(#chain.parts == 200)
end)

test("chain: 4-match at gap leads to another 3-match and leaves distinct neighbors", function()
    local chain = pattern(30)
    local gems = { "yellow", "yellow", "red", "red", "orange", "red", "red", "yellow" }
    for i, gem in ipairs(gems) do chain.parts[i].gem = gem end
    local next_part = chain.parts[9]
    next_part.hp = 17
    local result = chain:kill(5)
    assert(#result.matches == 2 and result.matches[1].gem == "red" and result.matches[1].count == 4)
    assert(result.matches[2].gem == "yellow" and result.matches[2].count == 3)
    assert(result.removed == 8 and #chain.parts == 22 and not result.won)
    assert(chain.parts[1] == next_part and chain.parts[1].hp == 17)
end)

test("chain: visible tail refills, hidden gems stay hidden, ends do not wrap", function()
    local c = pattern(22)
    for _, i in ipairs({1, 2, 19, 20, 21}) do c.parts[i].gem = "purple" end
    assert(c:kill(5).removed == 4)
    local tiny = pattern(4)
    tiny.parts[1].gem, tiny.parts[2].gem, tiny.parts[4].gem = "blue", "blue", "blue"
    assert(tiny:kill(2).removed == 1)
end)

test("chain: thresholds, saves, attack faces and a complete run", function()
    local c = pattern(200)
    c.parts[1].hp = 37
    local saved = c:save()
    local transitions = {}
    while #c.parts > 0 do
        local n = #c.parts
        local layout, used, sides = c:layout(), {}, {}
        local shots = c:attacks()
        assert(#shots == math.min(n, n <= 50 and 8 or n <= 100 and 4 or 2))
        for _, i in ipairs(shots) do
            local side = layout[i].side
            assert(not used[i] and layout[i].slot <= 5)
            used[i] = true
            sides[side] = (sides[side] or 0) + 1
            assert(sides[side] <= (n <= 50 and 2 or 1))
        end
        if n > 100 then assert(layout[shots[2]].side - layout[shots[1]].side == 2) end
        local result = c:kill(math.min(n, 20))
        if result.phase_changed then transitions[#transitions + 1] = c.phase end
        assert(result.won == (#c.parts == 0))
        if not result.won then assert(c.parts[1].hp == 37) end
        c = Chain.load(c:save())
    end
    assert(table.concat(transitions, ",") == "1,2,3" and #saved.parts == 200 and #c:attacks() == 0)
    saved.parts[1].hp = 0
    test.raises("dead part", function() Chain.load(saved) end)
end)

test("chain: preview uses exactly one refill and consumes no RNG, HP or move", function()
    local c = pattern(22)
    c.random = function() error("preview consumed RNG") end
    c.parts[18].gem, c.parts[19].gem, c.parts[21].gem = "yellow", "yellow", "yellow"
    c.parts[20].hp = 4
    assert(table.concat(c:moves(), ",") == "20")
    assert(c.parts[20].hp == 4 and #c.parts == 22)
    c.parts[21].gem, c.parts[22].gem = "green", "yellow"
    assert(#c:moves() == 0 and #pattern(3):moves() == 0)
end)
