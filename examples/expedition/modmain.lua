local chain = GetModConfigData("api_style") == "chain"
local app = require("mdst").new(env):prefab_file("fk_expedition")
require("fk_expedition.main")(app, GLOBAL, chain)
app:finish()
