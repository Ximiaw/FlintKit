-- 客户端只读同步字段，服务端根据玩家位置选目标。
local function summary(G, player)
    local state = player and player.fk_readout
    if not state or not player:IsValid() then return "" end
    local x, _, z = player.Transform:GetWorldPosition()
    local target = G.TheSim:FindEntities(x, 0, z, 14, { "fk_training_prism" })[1]
    local line = ("蓄力 %d/3    胜场 %d"):format(state:get("charge"), state:get("wins"))
    if not target or not target.fk_meter then return line end
    local m = target.fk_meter
    return line .. ("\n晶柱 %d/300    盾 %d    阶段 %d%s"):format(
        m:get("hp"), m:get("shield"), m:get("phase"), m:get("rage") and "  狂暴" or "")
end

return function(app, G, chain)
    local function hook_callback(controls)
        local Button = require("widgets/textbutton")
        local Text = require("widgets/text")
        local button = controls.topleft_root:AddChild(Button())
        button:SetTextSize(28)
        button:SetText("【训练】召唤 / 共鸣")
        button:SetPosition(244, -45)
        button:SetOnClick(function() app:send("server", nil, "train") end)
        local info = controls.topleft_root:AddChild(Text(G.BODYTEXTFONT, 23))
        info:SetPosition(244, -94)
        info:SetClickable(false)
        local last
        info.inst:DoPeriodicTask(.2, function()
            local line = summary(G, controls.owner)
            if line ~= last then
                info:SetString(line)
                last = line
            end
        end)
    end
    if chain then
        app:hooks():new():set_kind("class"):set_target("widgets/controls"):set_fn(hook_callback):finish()
    else
        app:add("hooks", { kind = "class", target = "widgets/controls", fn = hook_callback })
    end
end
