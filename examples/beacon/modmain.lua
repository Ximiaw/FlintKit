local app = require("mdst").new(env):prefab_file("fk_beacon_site")
local chain = GetModConfigData("api_style") == "chain"
local kit = require("mdst.gameplay")(app)
kit.network = require("mdst.foundations")(app, { "network" }).network
kit.ui = require("mdst.adventure")(app, { "ui" }).ui
app:use("placers", require("mdst.placers"), 42)
require("fk_beacon.station")(app, GLOBAL, chain)
local trade = require("fk_beacon.runtime")(app, kit, chain)
local activate = require("fk_beacon.social")(app, kit, GLOBAL, chain, trade)
require("fk_beacon.interaction")(app, kit, chain, activate)
app:finish()
