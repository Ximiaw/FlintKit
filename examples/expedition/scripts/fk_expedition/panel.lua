local function read(p, key)
    if p.fk_explorer then return p.fk_explorer:get(key) end
end

local function line(name)
    return function(p) return read(p, name) end
end

local function hint(fallback)
    return function(p, panel)
        if p:HasTag("playerghost") then return "复活后可继续远征" end
        local message = read(p, "hint")
        local same_page = not panel.hint_page or panel.hint_page == panel.current.id
        if same_page and message and message ~= "" then return message end
        if type(fallback) == "function" then return fallback(p) end
        return fallback
    end
end

local function camp(p)
    local quest = read(p, "quest")
    if quest == "ready" then return "遗迹已清，别忘了领取奖励" end
    if quest == "active" then return "在遗迹页挑战两室守卫" end
    return "接下委托，再去遗迹挑战守卫"
end

local function active(p) return read(p, "run") == "active" end
local function idle(p) return not active(p) end

return function(app, chain)
    local function action(id, label, allowed)
        return {
            id = id, label = label,
            enabled = function(p)
                return p.fk_explorer ~= nil and not p:HasTag("playerghost") and (not allowed or allowed(p))
            end,
            click = function(p, panel)
                panel.hint_page = panel.current.id
                if id == "buy" or id == "sell" then
                    app:send("server", nil, "act", id, read(p, "request"))
                else
                    app:send("server", nil, "act", id)
                end
            end,
        }
    end
    local pages = {
        {
            id = "camp", title = "营地", icon = "tab_build.tex",
            rows = { line("town"), hint(camp) },
            actions = {
                action("accept", "接取委托", function(p) return read(p, "quest") == "open" end),
                action("claim", "领取奖励", function(p) return read(p, "quest") == "ready" end),
                action("buy", "买星砂 · 5 币"), action("sell", "卖星砂 · 2 币"),
            },
        },
        {
            id = "forge", title = "整备", icon = "tab_gemology.tex", columns = 3,
            rows = { line("growth"), hint("强化、镶嵌各消耗 1 星砂") },
            meter = function(p) return read(p, "power") or 0, 30 end,
            actions = {
                action("equip", function(p) return read(p, "equipped") and "卸下" or "穿戴" end),
                action("upgrade", "强化", line("equipped")), action("socket", "镶嵌", line("equipped")),
                action("train", "修炼"), action("promote", "转职"),
            },
        },
        {
            id = "ruins", title = "遗迹", icon = "tab_fight.tex",
            rows = { line("ruins"), hint("守卫变成金色时会减伤") },
            actions = {
                action("enter", function(p)
                    return read(p, "run") == "paused" and "继续挑战" or "进入遗迹"
                end, idle),
                action("travel", function(p) return read(p, "away") and "返回原地" or "前往星林" end, idle),
                action("strike", "攻击守卫", active),
                action("leave", "放弃挑战", function(p) return active(p) or read(p, "run") == "paused" end),
            },
        },
    }
    if chain then
        app:ui():new()
            :set_id("expedition"):set_group("flintkit"):set_title("星火远征"):set_icon("tab_book.tex"):set_open(false)
            :set_width(354):set_x(374):set_y(-45):set_columns(2):set_pages(pages):finish()
    else
        app:add("ui", {
            id = "expedition", group = "flintkit", title = "星火远征", icon = "tab_book.tex", open = false,
            width = 354, x = 374,
            y = -45, columns = 2, pages = pages,
        })
    end
end
