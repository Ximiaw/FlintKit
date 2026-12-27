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

test("migration guide: modmain and the prefab file publish a single item", function()
    local blocks = snippets("docs/migration.md")
    local env = {
        Prefab = function(name, factory) return { name = name, factory = factory } end,
        CreateEntity = error, MakeInventoryPhysics = error,
    }
    blocks[1](env)
    assert(#env.PrefabFiles == 1 and env.PrefabFiles[1] == "garden_items")
    local items = { blocks[2](env) }
    assert(#items == 1 and items[1].name == "garden_pin" and type(items[1].factory) == "function")
end)

test("README: each API registers the same single rope recipe", function()
    local blocks = snippets("README.md")
    assert(#blocks == 2)
    for _, run in ipairs(blocks) do
        local count = 0
        run({
            GLOBAL = { TECH = { NONE = {} }, STRINGS = {} },
            Ingredient = function(name, amount) return { type = name, amount = amount } end,
            AddRecipe2 = function(name, items, tech, config, filters)
                assert(name == "garden_rope" and #items == 2 and tech)
                assert(items[1].type == "cutgrass" and items[1].amount == 2)
                assert(items[2].type == "twigs" and items[2].amount == 1)
                assert(config.product == "rope" and filters[1] == "REFINE")
                count = count + 1
            end,
        })
        assert(count == 1)
    end
end)

test("API guide: execute both skills, batch registration and a custom adapter", function()
    local blocks = snippets("docs/api.md")
    assert(#blocks == 4)
    for i = 1, 2 do
        local kit = blocks[i]({ GetTime = os.clock })
        local spec = kit.skill.definitions.pulse
        assert(spec.cooldown == 2 and spec.cost.hunger == 1 and spec.persist == false)
        local event
        spec.cast({ PushEvent = function(_, name) event = name end })
        assert(event == "garden_pulse")
    end
    local env = { STRINGS = {} }
    blocks[3](env)
    assert(env.STRINGS.NAMES.GARDEN_SEED == "花种" and env.STRINGS.NAMES.GARDEN_LEAF == "嫩叶")
    local greetings = blocks[4]({})
    assert(greetings.hello.lines[1] == "欢迎" and greetings.hello.labels.zh == "问候")
end)

test("API reference lists every method in the 30 field-based modules", function()
    local app = require("mdst").new({})
    require("mdst.foundations")(app)
    require("mdst.adventure")(app)
    require("mdst.gameplay")(app)
    app:use("worldgen", require("mdst.worldgen").adapter())
    app:use("regimes", require("mdst.regimes").adapter())
    app:use("placers", require("mdst.placers"), 42)
    local listed = 0
    for line in io.lines("docs/api.md") do
        local module, fields, lists, maps = line:match("^| %[(%w+)%]%([^)]*%) | ([^|]+) | ([^|]+) | ([^|]+) |$")
        if module then
            local methods = app:module(module).entry.adapter.methods
            local found = {}
            local function verify(prefix, names)
                for name in names:gmatch("[%w_]+") do
                    local key = prefix .. name
                    assert(type(methods[key]) == "function" and not found[key], module .. "." .. key)
                    found[key] = true
                end
            end
            verify("set_", fields)
            verify("add_", lists)
            verify("add_", maps)
            for key in pairs(methods) do assert(found[key], "undocumented " .. module .. "." .. key) end
            listed = listed + 1
        end
    end
    assert(listed == 30)
end)

test("custom adapter example installs a replicable component", function()
    local blocks = snippets("docs/architecture.md")
    local name
    blocks[3]({ AddReplicableComponent = function(id) name = id end })
    assert(name == "garden_meter")
end)

test("custom adapter field rules allow metadata and flag a misspelled dialogue option", function()
    local rules = snippets("docs/architecture.md")[4]()
    rules.prepare = error
    local app = require("mdst").new({}):use("story", rules)
    app:add("story", { id = "intro", metadata = { draft = true }, nodes = {
        ask = { text = "Go?", options = { { labal = "Yes" } } },
    } })
    local issues = require("mdst.audit").scan(app)
    assert(#issues == 1 and issues[1] == "story[1].nodes.ask.options[1].labal: unknown field (did you mean label?)")
end)

test("all reference Lua snippets compile", function()
    for _, topic in ipairs({
        "character", "prefabs", "recipes", "modules", "migration", "relic-boss",
        "persistence", "network", "combat", "buff", "skill", "boss",
        "equipment", "profession", "quest", "economy", "ai", "dungeon", "ui", "worldgen", "expedition",
        "social", "runtime", "interaction", "tools",
    }) do
        snippets("docs/" .. topic .. ".md")
    end
end)

test("social guide creates a party through a real dialogue choice", function()
    local open, kit = snippets("docs/social.md")[1]({ TheWorld = { ismastersim = true } })
    local make = require("tests.entity").new
    local player = make()
    local view = open(player, make())
    assert(kit.dialogue:choose(player, view.revision, 1))
    assert(kit.party:get("trail"):leader(player) == player)
end)
