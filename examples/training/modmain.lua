local chain = GetModConfigData("api_style") == "chain"
local app = require("mdst").new(env):prefab_file("fk_training")
local kit = require("mdst.foundations")(app)
require("fk_training.guardian")(app, kit, GLOBAL, chain)
require("fk_training.player")(app, kit, GLOBAL, chain)
require("fk_training.panel")(app, GLOBAL, chain)
app:finish()
