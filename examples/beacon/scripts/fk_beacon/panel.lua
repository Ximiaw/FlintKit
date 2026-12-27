-- 对话按服务端修订号唤起。玩家手动收起后，同一版菜单不再抢占屏幕。
return function(app, _, chain, read, send)
    local function wake(player)
        local data = read(player)
        if data and data.options and #data.options > 0 then return data.revision end
    end
    local rows = {
        function(player)
            local data = read(player)
            return data and data.text or "烽火驿站"
        end,
        function(player)
            local data = read(player)
            return data and data.party
        end,
    }
    local list = {
        size = 4, empty = "右键点击附近的驿站开始对话",
        items = function(player)
            local data, options = read(player), {}
            for i, label in ipairs(data and data.options or {}) do
                options[i] = { id = i, label = label, hint = "选择后由驿站核对距离和条件" }
            end
            return options, data and data.revision
        end,
        choose = function(_, _, index, _, revision) send(index, revision) end,
    }
    if chain then
        app:ui():new()
            :set_id("beacon"):set_title("烽火驿站"):set_icon("tab_build.tex"):set_open(false)
            :set_width(390):set_x(544):set_y(-45):set_group("flintkit")
            :set_wake(wake):set_rows(rows):set_list(list):finish()
    else
        app:add("ui", {
            id = "beacon", title = "烽火驿站", icon = "tab_build.tex", open = false,
            width = 390, x = 544, y = -45, group = "flintkit",
            wake = wake, rows = rows, list = list,
        })
    end
end
