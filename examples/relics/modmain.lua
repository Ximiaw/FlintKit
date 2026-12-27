local chain = GetModConfigData("api_style") == "chain"
local app = require("mdst").new(env):prefab_file("fk_relics")
if GetModConfigData("boss") ~= false then
    require("fk_relics.boss")(app, GLOBAL, GetModConfigData("hints"), chain)
end
if GetModConfigData("rituals") ~= false then
    local rules = require("mdst.regimes").adapter()
    app:use("regimes", rules, 24)
    app:use("placers", require("mdst.placers"), 42)
    require("fk_relics.weather")(app, GLOBAL, chain)
    require("fk_relics.ecology")(app, GLOBAL, chain)
    require("fk_relics.altar")(app, GLOBAL, rules.definitions, chain)
end
app:finish()
