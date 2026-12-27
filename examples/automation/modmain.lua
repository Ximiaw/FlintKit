local app = require("mdst").new(env):prefab_file("fk_automation_machines")
local chain = GetModConfigData("api_style") == "chain"
local kit = require("mdst.foundations")(app, { "network", "persistence" })
local play = require("mdst.gameplay")(app, { "event", "action", "effects" })
app:use("placers", require("mdst.placers"), 42)
require("fk_automation.machines")(app, kit, play, GLOBAL, chain)
require("mdst.audit").check(app)
app:finish()
