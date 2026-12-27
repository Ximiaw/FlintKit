-- 展示文本来自驿站的固定短句。用一条网络字符串同步菜单，避免文字与版本错位。
local function read(p)
    local net = p.fk_beacon_menu
    if not net then return end
    local rows = {}
    for line in net:get("menu"):gmatch("[^\n]+") do rows[#rows + 1] = line end
    local data = { revision = tonumber(rows[1]) or 0, text = rows[2] or "欢迎来到驿站", options = {},
        party = net:get("team") }
    for i = 3, #rows do data.options[i - 2] = rows[i] end
    return data
end

local function alive(p)
    return p and p:IsValid() and p:HasTag("player") and not p:HasTag("playerghost")
        and p.components.health and not p.components.health:IsDead()
end

local function sync(p, view, reason)
    if not p:IsValid() or not p.fk_beacon_menu or not p.fk_beacon_menu.inst then return end
    local text = "对话已结束"
    if reason == "denied" then text = "请靠近驿站再试" end
    if reason == "timeout" then text = "对话已超时" end
    local rows = { view and view.revision or 0, view and view.text or text }
    for _, label in ipairs(view and view.options or {}) do rows[#rows + 1] = label end
    p.fk_beacon_menu:set("menu", table.concat(rows, "\n"))
end

return function(app, kit, G, chain, trade)
    local function group() return kit.party:get("travel") end
    local function refresh(p)
        if not p or not p:IsValid() or not p.fk_beacon_menu or not p.fk_beacon_menu.inst then return end
        local party = group()
        local members = party:members(p)
        local status = "尚未组队"
        if #members > 0 then
            status = (members[1] == p and "队长" or "队员") .. " · " .. #members .. " / 4 人"
        elseif party:inviter(p) then
            status = "收到邀请，向驿站问询后加入"
        end
        p.fk_beacon_menu:set("team", status)
    end
    local function changed(members, _, player)
        for _, member in ipairs(members) do refresh(member) end
        refresh(player)
    end
    local function attach(p)
        p.fk_beacon_menu = kit.network:attach(p, "fk_menu")
        if not G.TheWorld.ismastersim then return end
        refresh(p)
        p:ListenForEvent("death", function() kit.dialogue:close(p) end)
    end
    local function result(p, ok, yes, no)
        p.fk_message = ok and yes or no
        refresh(p)
    end
    local function invite(p)
        local party, nearest, best = group(), nil, 100
        for _, other in ipairs(G.AllPlayers) do
            if other ~= p and alive(other) and not party:leader(other) and not party:inviter(other) then
                local distance = p:GetDistanceSqToInst(other)
                if distance < best then nearest, best = other, distance end
            end
        end
        result(p, nearest and party:invite(p, nearest), "已邀请最近的旅人", "需要队长和附近的旅人")
    end
    local function accept(p)
        local party = group()
        result(p, party:accept(p, party:inviter(p)), "已加入小队", "暂无有效邀请")
    end
    local function exchange(p, station)
        local _, message = trade(p, station)
        p.fk_message = message
    end
    local function text(p) return p.fk_message or "需要物资，还是寻找旅伴？" end
    local nodes = {
        welcome = { text = text, options = {
            { label = "树枝 ×1 换燧石 ×1", next = "welcome", run = exchange },
            { label = "召集旅伴", next = "travel", run = function(p) p.fk_message = "小队最多四人" end },
            { label = "告辞" },
        } },
        travel = { text = text, options = {
            { label = "创建小队", next = "travel", run = function(p)
                result(p, group():create(p), "已创建小队", "你已在队伍中")
            end },
            { label = "邀请最近的旅人", next = "travel", run = invite },
            { label = "接受邀请", next = "travel", run = accept },
            { label = "离开小队", next = "travel", run = function(p)
                result(p, group():leave(p), "已离队", "你还没有小队")
            end },
            { label = "返回驿站", next = "welcome", run = function(p) p.fk_message = nil end },
        } },
    }
    local params = { { type = "integer", min = 1, max = 5 }, { type = "integer", min = 1, max = 2147483647 } }
    local fields = { { name = "menu", type = "string" }, { name = "team", type = "string" } }
    local function choose(p, index, revision) return kit.dialogue:choose(p, revision, index) end
    if chain then
        app:party():new():set_id("travel"):set_eligible(alive):set_on_change(changed):finish()
        app:dialogue():new():set_id("inn"):set_start("welcome"):set_guard(alive):set_range(4)
            :set_nodes(nodes):set_on_change(sync):finish()
        app:network():new():set_id("fk_menu"):set_fields(fields):finish()
        app:hooks():new():set_kind("player"):set_fn(attach):finish()
        app:rpc():new():set_name("choose"):set_to("server"):set_params(params)
            :set_interval(.15):set_guard(alive):set_fn(choose):finish()
    else
        app:add("party", { id = "travel", eligible = alive, on_change = changed })
        app:add("dialogue", {
            id = "inn", start = "welcome", guard = alive, range = 4, nodes = nodes, on_change = sync,
        })
        app:add("network", { id = "fk_menu", fields = fields })
        app:add("hooks", { kind = "player", fn = attach })
        app:add("rpc", { name = "choose", to = "server", params = params, interval = .15, guard = alive, fn = choose })
    end
    require("fk_beacon.panel")(app, kit, chain, read, function(index, revision)
        app:send("server", nil, "choose", index, revision)
    end)
    return function(p, station)
        kit.dialogue:close(p)
        p.fk_message = nil
        return kit.dialogue:open("inn", p, station)
    end
end
