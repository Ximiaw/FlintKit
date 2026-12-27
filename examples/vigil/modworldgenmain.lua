local app = require("mdst").new(env)
app:use("worldgen", require("mdst.worldgen").adapter(), 27)
local hollow = {
    id = "fkv_hollow", tile = "FOREST",
    insert_into = { ["Make a pick"] = 1, ["Speak to the king"] = 1 },
    data = {
        colour = { r = .24, g = .44, b = .38, a = 1 },
        contents = {
            countprefabs = { fkv_flower = 7, fireflies = 3, flower = 6, evergreen = 4 },
            distributepercent = .09, distributeprefabs = { grass = .4, sapling = .4, red_mushroom = .2 },
        },
    },
}
if GetModConfigData("api_style") == "chain" then
    app:worldgen():new():set_id("fkv_grove"):add_room(hollow):finish()
else
    app:add("worldgen", { id = "fkv_grove", rooms = { hollow } })
end
app:finish()
