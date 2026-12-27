-- Run from the repository root. Never look for a system-wide copy of mdst.
local root = os.getenv("MDST_EXAMPLE") or "."
package.path = root .. "/scripts/?.lua;./?.lua"
if root == "." then
    package.path = package.path .. ";./examples/relics/scripts/?.lua;./examples/training/scripts/?.lua"
    package.path = package.path .. ";./examples/expedition/scripts/?.lua;./examples/beacon/scripts/?.lua"
    package.path = package.path .. ";./examples/automation/scripts/?.lua;./examples/vigil/scripts/?.lua"
end
local test = require("tests.test")
local suites = #arg > 0 and arg or {
    "application", "builders", "dual", "modules", "prefabs", "character", "recipes", "example", "docs", "catalog",
    "chain", "regimes", "social", "beacon", "automation", "vigil", "interaction", "runtime",
    "persistence", "network", "combat", "buff", "skill", "boss", "training",
    "equipment", "profession", "quest", "economy", "ai", "dungeon", "ui", "worldgen", "expedition",
    "archive", "relic_boss", "relic_weather", "relic_ecology", "relics",
}
for _, name in ipairs(suites) do
    local before = test.count
    require("tests." .. name)
    assert(test.count > before, "empty test suite " .. name)
    print(name .. " (" .. (test.count - before) .. ")")
end
print(("%d tests, %d failures"):format(test.count, test.failures))
if test.failures > 0 then os.exit(1) end
