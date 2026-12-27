local chain = GetModConfigData("api_style") == "chain"
local app = require("mdst").new(env):prefab_file("fk_archive_trial")
require("fk_relics.boss")(app, GLOBAL, GetModConfigData("hints"), chain)
app:finish()
