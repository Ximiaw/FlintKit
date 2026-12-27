local app = require("mdst").new(env)
app:use("worldgen", require("mdst.worldgen").adapter(), 27)
app:add("worldgen", {
    id = "fk_stargrove",
    tiles = {{
        id = "fk_stardust",
        ground = { name = "meteor", noise_texture = "noise_meteor", cannotbedug = true },
        minimap = { name = "map_edge", noise_texture = "mini_meteor" },
    }},
    rooms = {{
        id = "fk_star_hollow", tile = "fk_stardust",
        data = {
            colour = { r = .12, g = .55, b = .68, a = 1 },
            contents = {
                countprefabs = { moonglass_rock = 3, flower = 6 },
                distributepercent = .08, distributeprefabs = { sapling = .5, grass = .4, blue_mushroom = .1 },
            },
        },
    }},
    tasks = {{
        id = "fk_star_wood", tile = "GRASS", rooms = { fk_star_hollow = 2 }, tasksets = { "default" },
        data = {
            background_room = "BGGrass", locks = LOCKS.NONE, keys_given = { KEYS.TIER1 },
            colour = { r = .24, g = .62, b = .71, a = 1 },
            room_choices = { Clearing = 1 },
        },
    }},
})
app:finish()
