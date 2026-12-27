local test = require("tests.test")
local compile = loadstring or load

local function snippets(path)
    local file = assert(io.open(path, "r"))
    local text = file:read("*a")
    file:close()
    local blocks = {}
    for code in text:gmatch("```lua\r?\n(.-)\r?\n```") do
        -- Pass an environment explicitly, without polluting the test VM.
        local chunk = assert(compile("local env = ...\n" .. code, "@" .. path))
        blocks[#blocks + 1] = chunk
    end
    assert(#blocks > 0, "no Lua examples found in " .. path)
    return blocks
end

test("README example makes one rope recipe", function()
    local count = 0
    snippets("README.md")[1]({
        GLOBAL = { TECH = { NONE = {} }, STRINGS = {} },
        Ingredient = function(name, amount) return { type = name, amount = amount } end,
        AddRecipe2 = function(name, items, tech, options, filters)
            assert(name == "garden_rope" and #items == 2 and tech)
            assert(options.product == "rope" and filters[1] == "REFINE")
            count = count + 1
        end,
    })
    assert(count == 1)
end)

test("custom adapter example installs a replicable component", function()
    local blocks = snippets("docs/architecture.md")
    local name
    blocks[#blocks]({ AddReplicableComponent = function(id) name = id end })
    assert(name == "garden_meter")
end)

test("all reference Lua snippets compile", function()
    for _, topic in ipairs({
        "character", "prefabs", "recipes", "modules", "migration", "relic-boss",
        "persistence", "network", "combat", "buff", "skill", "boss",
        "equipment", "profession", "quest", "economy", "ai", "dungeon", "ui", "worldgen", "expedition",
    }) do
        snippets("docs/" .. topic .. ".md")
    end
end)
