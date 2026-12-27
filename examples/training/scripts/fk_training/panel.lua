-- 按钮只发送意图。附近的晶柱用于显示，真实目标由主模拟端重新选择。
return function(app, G, chain)
    require("mdst.adventure")(app, { "ui" })
    local function summary(p)
        local state = p.fk_readout
        if not state then return "" end
        return ("蓄力 %d/3    胜场 %d"):format(state:get("charge"), state:get("wins"))
    end
    local function status(p)
        local x, _, z = p.Transform:GetWorldPosition()
        local target = G.TheSim:FindEntities(x, 0, z, 14, { "fk_training_prism" })[1]
        if not target or not target.fk_meter then return "附近没有晶柱" end
        local m = target.fk_meter
        return ("晶柱 %d/300   盾 %d   阶段 %d%s"):format(
            m:get("hp"), m:get("shield"), m:get("phase"), m:get("rage") and "  狂暴" or "")
    end
    local train = { id = "train", label = "召唤 / 共鸣", click = function() app:send("server", nil, "train") end }
    if chain then
        app:ui():new():set_id("training"):set_title("共鸣训练场"):set_icon("tab_fight.tex")
            :set_group("flintkit"):set_x(450):set_y(-45):set_width(354):set_open(false)
            :add_row(summary):add_row(status):add_action(train):finish()
    else
        app:add("ui", {
            id = "training", title = "共鸣训练场", icon = "tab_fight.tex", group = "flintkit",
            x = 450, y = -45, width = 354, open = false, rows = { summary, status }, actions = { train },
        })
    end
end
