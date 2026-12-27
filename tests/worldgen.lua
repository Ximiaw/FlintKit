local kit = require("tests.kit")
local test = require("tests.test")
local function fixture()
    local log = {}
    local env = { WORLD_TILES = { GRASS = 1 } }
    function env.AddTile(id, range)
        assert(id == "STAR" and range == "LAND")
        env.WORLD_TILES[id] = 275
        log[#log + 1] = id
    end
    for _, name in ipairs({ "AddRoom", "AddTask", "AddTaskSetPreInit", "AddTaskPreInit", "AddLevelPreInit" }) do
        env[name] = function(id, data)
            log[#log + 1] = id
            log[id] = data
        end
    end
    local app = kit().new(env)
    app:use("worldgen", kit("worldgen").adapter())
    local surface = { name = "meteor", noise_texture = "noise_meteor" }
    local config = {
        id = "grove", tiles = { { id = "star", ground = surface, minimap = surface } },
        rooms = {{ id = "cove", tile = "star", insert_into = { Clearing = 2 }, data = { contents = {} } }},
        tasks = {{ id = "woods", rooms = { cove = 1 }, tile = "GRASS", tasksets = { "default" },
            data = { background_room = "BGGrass" } }},
        patches = {{ kind = "level", target = "forest", fn = function(def) def.extra = true end }},
    }
    return app, config, log, env
end

test("worldgen: order, resolved ids, hooks and defensive copy", function()
    local app, c, log = fixture()
    app:add("worldgen", c):prepare()
    c.tasks[1].rooms.cove = 12
    assert(#log == 0)
    app:finish()
    assert(table.concat(log, ",") == "STAR,cove,Clearing,woods,default,forest")
    assert(log.cove.value == 275 and log.woods.room_bg == 1 and log.woods.room_choices.cove == 1)
    assert(not c.rooms[1].data.value and not c.tasks[1].data.room_choices)
    local def = { tasks = { "existing" }, room_choices = {} }
    log.default(def)
    log.default(def)
    log.Clearing(def)
    assert(def.room_choices.cove == 2 and #def.tasks == 2 and def.tasks[2] == "woods")
    def.room_choices.cove = 7
    log.Clearing(def)
    log.forest(def)
    assert(def.room_choices.cove == 7 and def.extra)
end)

test("worldgen: invalid definitions never register earlier tiles", function()
    local cases = {
        { "tile range", function(c) c.tiles[1].range = "bad" end },
        { "existing tile", function(c) c.tiles[1].id = "grass" end },
        { "unknown tile", function(c) c.rooms[1].tile = "nope" end },
        { "unknown room", function(c) c.tasks[1].rooms.typo = 1 end },
        { "integer", function(c) c.tasks[1].rooms.cove = 1.5 end },
        { "duplicate", function(c) c.rooms[2] = c.rooms[1] end },
        { "cyclic", function(c) c.foo = c end },
        { "AddLevelPreInit", function(_, env) env.AddLevelPreInit = nil end },
    }
    for _, case in ipairs(cases) do
        local app, c, log, env = fixture()
        case[2](c, env)
        test.raises(case[1], function() app:add("worldgen", c):finish() end)
        assert(#log == 0)
    end
end)

test("worldgen: launch packaged worldgen entry and check intended patch target", function()
    local _, _, log, env = fixture()
    env.GetModConfigData = require("tests.style")
    env.env, env.require, env.LOCKS, env.KEYS = env, require, { NONE = {} }, { TIER1 = 1 }
    env.AddTile = function(name) env.WORLD_TILES[name] = 300 end
    local file = (os.getenv("MDST_EXAMPLE") or "examples/expedition") .. "/modworldgenmain.lua"
    if setfenv then setfenv(assert(loadfile(file)), env)() else assert(loadfile(file, "t", env))() end
    local set = { tasks = {} }
    log.default(set)
    assert(set.tasks[1] == "fk_star_wood" and not log.cave_default)
    assert(log.fk_star_wood.room_choices.fk_star_hollow == 2 and log.fk_star_hollow.value == 300)
end)
