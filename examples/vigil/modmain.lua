local app = require("mdst").new(env):prefab_file("fk_vigil")
local chain = GetModConfigData("api_style") == "chain"
local intensity = GetModConfigData("intensity")
require("fk_vigil.main")(app, GLOBAL, chain, intensity)
require("mdst.audit").check(app)
app:finish()
