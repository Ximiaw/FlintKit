-- 成交次数是存档真值，声望和标签从它重建。
local Ledger = require("mdst.component").class(function(self)
    self.count = 0
end)

function Ledger:Refresh()
    self.reputation:set("trade", { add = self.count })
    self.reputation:set("milestone", { add = math.floor(self.count / 5) * 2 })
end

function Ledger:Record()
    self.count = self.count + 1
    self:Refresh()
end

function Ledger:OnSave()
    return { count = self.count }
end

function Ledger:OnLoad(data)
    local count = type(data) == "table" and data.count
    if type(count) == "number" and count >= 0 and count % 1 == 0 then
        self.count = count
        self:Refresh()
    end
end

return Ledger
