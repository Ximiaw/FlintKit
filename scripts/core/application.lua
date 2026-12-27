-- Compatibility entry point. Keep the returned app when splitting a chain.
local mdst = require("mdst")
return {
    init = function(_, env, args) return mdst.new(env, args) end,
}
