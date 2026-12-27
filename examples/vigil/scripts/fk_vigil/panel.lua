local function read(p, key)
    if p.fkv_net and p.fkv_net.inst then return p.fkv_net:get(key) end
end

local function line(key)
    return function(p) return read(p, key) end
end

local function tip(fallback)
    return function(p)
        if p:HasTag("playerghost") then return "复活后再来守夜吧" end
        local hint = read(p, "hint")
        return hint and hint ~= "" and hint or fallback
    end
end

local function menu(p)
    local lines = {}
    for text in (read(p, "menu") or ""):gmatch("[^\n]+") do lines[#lines + 1] = text end
    return lines
end

local function wake(p, panel)
    local rev = tonumber(menu(p)[1]) or 0
    local key, page
    if read(p, "active") then
        key, page = "active", "battle"
    elseif rev > 0 then
        key, page = rev, "tower"
    end
    if key and panel.wake_key ~= key and panel.current.id ~= page then
        p:DoTaskInTime(0, function()
            if panel.owner == p and panel.wake_key == key and panel.open then panel:select(page) end
        end)
    end
    return key
end

return function(game)
    local app = game.app
    local function button(id, label, hint, confirm)
        return {
            id = id, label = label, hint = hint, confirm = confirm,
            enabled = function(p)
                if p:HasTag("playerghost") or (read(p, "token") or 0) == 0 then return false end
                local battle = id == "spark" or id == "soothe" or id == "special" or id == "stop"
                return read(p, "active") == battle
            end,
            click = function(p) app:send("server", nil, "act", id, read(p, "token")) end,
        }
    end
    local pages = {
        {
            id = "tower", title = "灯塔", rows = {
                function(p) return menu(p)[2] or "在守夜人分类制作灯塔和夜灯花" end,
                tip("两片花瓣和两根草可以种花"),
            },
            list = {
                size = 4, empty = "采花取粉 · 右键灯塔拨灯",
                items = function(p)
                    local rows, options = menu(p), {}
                    for i = 3, #rows do options[i-2] = { id = i-2, label = rows[i] } end
                    return options, tonumber(rows[1]) or 0
                end,
                choose = function(_, _, index, _, revision) app:send("server", nil, "choose", index, revision) end,
            },
        },
        {
            id = "battle", title = "守夜",
            rows = { line("fight"), line("career"), line("spells"), tip("避开灼印，队长勿走出十六步") },
            meter = function(p) return read(p, "current"), read(p, "maximum") end,
            actions = {
                button("spark", "引火", "攻击十步内最近的蛾"),
                button("soothe", "净身", "消耗 4 饥饿，治疗自己并清除灼伤"),
                button("special", "职业技", "执火人群攻，养灯师为附近队友疗伤"),
                button("stop", "退出守夜", "队长退出会结束本轮", "确定退出本轮守夜？"),
            },
        },
        {
            id = "forge", title = "灯镜",
            rows = { line("quest"), line("career"), line("gear"), line("wallet"), tip("添粉、通关后手动领奖") },
            actions = {
                button("claim", "交委托", "补领战利品，领取所有已完成的委托"),
                button("buy", "购琥珀", "消耗六枚灯币，库存每天补充"),
                button("improve", "磨镜", "一块琥珀提升四点引火，最多四次"),
                button("sun", "嵌日珠", "消耗一块琥珀，引火加五", "永久占一个孔，嵌日珠？"),
                button("dew", "嵌露珠", "消耗一块琥珀，治疗加四", "永久占一个孔，嵌露珠？"),
                button("warden", "执火人", "灼浪消耗四点饥饿，攻击附近群蛾", "永久转职执火人？"),
                button("herbalist", "养灯师", "甘露消耗五点饥饿，治疗附近队友", "永久转职养灯师？"),
            },
        },
        {
            id = "team", title = "同行",
            rows = { line("team"), tip("靠近灯塔，队员准备后队长敲钟") },
            actions = {
                button("create", "建队", "最多四位守夜人"),
                button("invite", "邀身边人", "邀请十二步内最近的独行者"),
                button("accept", "应邀", "在邀请人身边加入"),
                button("decline", "婉拒", "拒绝本次邀请"),
                button("ready", "切换准备", "同意参加下一轮，开战时须在塔旁八步内"),
                button("leave", "离队", "队长离开后顺位接任"),
            },
        },
    }
    if game.chain then
        app:ui():new():set_id("fkv"):set_group("flintkit"):set_title("蛾灯守夜人"):set_open(false)
            :set_icon("tab_gemology.tex"):set_x(365):set_y(-45):set_width(402):set_pages(pages):set_wake(wake):finish()
    else
        game.declare("ui", {
            id = "fkv", group = "flintkit", title = "蛾灯守夜人", icon = "tab_gemology.tex", open = false,
            x = 365, y = -45, width = 402, pages = pages, wake = wake,
        })
    end
end
