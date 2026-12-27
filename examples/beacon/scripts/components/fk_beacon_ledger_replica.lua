-- 由 DST 同步标签。客户端可读资格，不能改账本。
local Replica = require("mdst.component").class(function() end)

function Replica:IsTrusted()
    return self.inst:HasTag("fk_beacon_trusted")
end

return Replica
