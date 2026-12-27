local function line(name)
    return function(p)
        if name == "hint" and p:HasTag("playerghost") then return "复活后可继续远征" end
        return p.fk_explorer and p.fk_explorer:get(name)
    end
end

return function(app)
    local function action(id, label)
        return {
            id = id, label = label,
            enabled = function(p) return p.fk_explorer ~= nil and not p:HasTag("playerghost") end,
            click = function(p)
                if id == "buy" or id == "sell" then
                    app:send("server", nil, "act", id, p.fk_explorer:get("request"))
                else
                    app:send("server", nil, "act", id)
                end
            end,
        }
    end
    app:add("ui", {
        id = "expedition", title = "星火远征", width = 402, x = 378, columns = 4,
        rows = { line("town"), line("growth"), line("ruins"), line("hint") },
        meter = function(p) return p.fk_explorer and p.fk_explorer:get("power") or 0, 30 end,
        actions = {
            action("accept", "接委托"), action("claim", "领奖"), action("buy", "买砂 5"), action("sell", "卖砂 2"),
            action("equip", "穿脱"), action("upgrade", "强化"), action("socket", "镶嵌"), action("train", "修炼"),
            action("promote", "转职"), action("enter", "进入"), action("strike", "攻击"), action("leave", "退出"),
            action("travel", "星林往返"),
        },
    })
end
