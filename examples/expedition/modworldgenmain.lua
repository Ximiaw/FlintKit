local chain = GetModConfigData("api_style") == "chain"
local app = require("mdst").new(env)
app:use("worldgen", require("mdst.worldgen").adapter(), 27)

local tile = {
    id = "fk_stardust",
    ground = { name = "meteor", noise_texture = "noise_meteor", cannotbedug = true },
    minimap = { name = "map_edge", noise_texture = "mini_meteor" },
}
local room = {
    id = "fk_star_hollow", tile = "fk_stardust",
    data = {
        colour = { r = .12, g = .55, b = .68, a = 1 },
        contents = {
            countprefabs = { moonglass_rock = 3, flower = 6 },
            distributepercent = .08, distributeprefabs = { sapling = .5, grass = .4, blue_mushroom = .1 },
        },
    },
}
local task = {
    id = "fk_star_wood", tile = "GRASS", rooms = { fk_star_hollow = 2 }, tasksets = { "default" },
    data = {
        background_room = "BGGrass", locks = LOCKS.NONE, keys_given = { KEYS.TIER1 },
        colour = { r = .24, g = .62, b = .71, a = 1 },
        room_choices = { Clearing = 1 },
    },
}

if chain then
    app:worldgen():new()
        :set_id("fk_stargrove")
        :add_tile(tile):add_room(room):add_task(task):finish()
else
    app:add("worldgen", { id = "fk_stargrove", tiles = { tile }, rooms = { room }, tasks = { task } })
end
app:finish()
