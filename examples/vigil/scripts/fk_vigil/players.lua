local controllers = { "rewards", "shop", "gear", "skills", "job", "buffs", "kindle", "watch", "gather" }
local function save(p)
    local data = { wins = p.fkv.wins }
    for _, key in ipairs(controllers) do data[key] = p.fkv[key]:save() end
    return data
end

local function validate(data)
    for _, key in ipairs(controllers) do if type(data[key]) ~= "table" then return false end end
    return data.wins == data.rewards.last and type(data.wins) == "number" and data.wins >= 0 and data.wins % 1 == 0
end

local function set(p, key, value)
    if not p.fkv_net.inst then return end
    local net = p.fkv_net
    if net:get(key) ~= value then net:set(key, value) end
end

local function progress(run)
    if not run or not run.ticket then return "守夜前请备好食物和护甲", 0, 0 end
    local rt, seconds = run.runtime, math.ceil(run:remaining())
    if run.index == 3 then
        local hp = rt.mobs[1].components.health
        local title = rt.boss.enraged and "狂怒" or "蛾后 " .. rt.boss.phase .. " 阶"
        local n = math.ceil(hp.currenthealth)
        return ("%s · %d 血 · %d 秒"):format(title, n, seconds), n, hp.maxhealth
    end
    local first = run.index == 1
    local title = first and "击退扑火蛾" or "靠近橙色灯芯"
    return ("%s · 余 %d · %d 秒"):format(title, rt.left, seconds), rt.left, first and #rt.mobs or (run.eclipse and 5 or 3)
end

local function group(team, p)
    local members, ready = team:members(p), 0
    if team:inviter(p) then return "收到邀请 · 请在同行页应答" end
    if #members == 0 then return "独行 · 也可以创建四人小队" end
    for _, q in ipairs(members) do if q.fkv.ready then ready = ready + 1 end end
    local role = team:leader(p) == p and "队长" or p.fkv.ready and "已准备" or "未准备"
    return ("%s · %d/4 人 · %d 人待命"):format(role, #members, ready)
end

local function journal(s)
    local pending = s.rewards:pending_count()
    if pending > 0 then return "战利品待补领 ×" .. pending .. " · 点交委托" end
    if s.kindle:state() == "active" then return "初火 · 为灯塔添一次粉" end
    if s.kindle:state() == "ready" then return "初火可交付 · 领奖后可转职" end
    local win = s.watch:state() == "ready" and "可交付" or "待通关"
    return ("添粉 %d/3 · 守夜%s"):format(s.gather:progress("dust"), win)
end

local function party_actions(game, actions)
    local function team() return game.kit.party:get("keepers") end
    game.declare("party", {
        id = "keepers", limit = 4, timeout = 40, eligible = game.alive,
        on_change = function(_, why, actor)
            if actor and actor.fkv and why == "leave" then actor.fkv.ready = false end
        end,
    })
    actions.create = function(p) return team():create(p), "创建小队" end
    actions.invite = function(p)
        local party, best, nearest = team(), 144, nil
        for _, q in ipairs(game.G.AllPlayers) do
            if q ~= p and game.alive(q) and not q.fkv.run and not party:leader(q) and not party:inviter(q) then
                local d = p:GetDistanceSqToInst(q)
                if d <= best then nearest, best = q, d end
            end
        end
        if not nearest or not party:invite(p, nearest) then return false, "需要队长、空位和附近的旅人" end
        game.message(nearest, "有人邀你同行 · 打开同行页")
        return true, "已邀请附近旅人，等待应答"
    end
    actions.accept = function(p)
        local party = team()
        local leader = party:inviter(p)
        if not leader or p:GetDistanceSqToInst(leader) > 144 then return false, "请靠近邀请人再试" end
        return party:accept(p, leader), "加入小队"
    end
    actions.decline = function(p) return team():decline(p), "婉拒邀请" end
    actions.leave = function(p) return team():leave(p), "离开小队" end
    actions.ready = function(p)
        local leader = team():leader(p)
        if not leader or leader == p then return false, "仅队员需要准备" end
        p.fkv.ready = not p.fkv.ready
        return true, p.fkv.ready and "请在灯塔八步内等待" or "已取消准备"
    end
end

local function commands(game)
    local actions = {
        claim = function(p)
            local rewards = p.fkv.rewards
            if rewards:pending_count() == 0 then return game.claim(p) end
            local paid = rewards:retry()
            local claimed = game.claim(p)
            if not paid then return claimed, "仍有战利品待补领 · 请检查背包" end
            return true, claimed and "已补领战利品并交付委托" or "已补领战利品"
        end,
        buy = function(p)
            local shop = p.fkv.shop
            if shop:buy("amber", 1, shop:next_request()) then return true, "获得一块琥珀" end
            return false, "灯币或库存不足"
        end,
        improve = function(p)
            if p.fkv.gear:upgrade("glass") then return true, "灯镜强化成功" end
            return false, "灯镜已满级或缺少琥珀"
        end,
        stop = function(p)
            local run = p.fkv.run
            if not run then return false, "未在守夜" end
            if run.inst == p then run:leave() else p.fkv.run, p.fkv.session = nil, nil end
            return true, "已退出守夜"
        end,
    }
    party_actions(game, actions)
    for _, id in ipairs({ "warden", "herbalist" }) do
        actions[id] = function(p)
            if p.fkv.job:promote(id) then return true, "转职成功" end
            return false, "仅限二级以上拾灯人"
        end
    end
    for _, id in ipairs({ "sun", "dew" }) do
        actions[id] = function(p)
            if p.fkv.gear:socket("glass", id) then return true, "嵌珠成功" end
            return false, "没有空槽或琥珀"
        end
    end
    local errors = { range = "十步内没有蛾群", disabled = "转职后解锁", hunger = "饥饿值不足",
        cooldown = "尚未冷却", outside = "需在守夜范围内" }
    local spells = { spark = true, soothe = true, special = true }
    local function use(p, key, token)
        local s = p.fkv
        if token ~= s.token then return false end
        s.token = token % 2147483647 + 1
        set(p, "token", s.token)
        local ok, text
        if spells[key] then
            local id = key == "special" and (s.job:has_skill("balm") and "balm" or "blaze") or key
            local reason
            ok, reason = s.skills:cast(id)
            if not ok then text = errors[reason] or "暂时无法施放" end
        elseif s.run and key ~= "stop" then
            text = "守夜结束后再操作"
        else
            ok, text = actions[key](p)
            if not ok and (key == "create" or key == "leave" or key == "decline" or key == "accept") then
                text = "请检查小队和邀请状态"
            end
        end
        if text then game.message(p, text) end
        game.refresh(p)
        return ok == true
    end
    game.declare("rpc", {
        name = "act", to = "server", interval = .15,
        params = { { type = "string", min = 1, max = 16 }, { type = "integer", min = 1, max = 2147483647 } },
        guard = function(p, key) return game.alive(p) and (actions[key] or spells[key]) ~= nil end,
        fn = use,
    })
end

return function(game)
    local kit, G, declare = game.kit, game.G, game.declare
    local fields = { { name = "token", type = "uint" }, { name = "current", type = "ushortint" },
        { name = "maximum", type = "ushortint" }, { name = "active", type = "bool" } }
    for _, name in ipairs({ "menu", "team", "hint", "career", "gear", "quest", "fight", "wallet", "spells" }) do
        fields[#fields + 1] = { name = name, type = "string" }
    end
    declare("network", { id = "fkv_watch", namespace = "fk_vigil", fields = fields })
    function game.message(p, text)
        p.fkv.expires = G.GetTime() + 5
        set(p, "hint", text)
    end
    function game.refresh(p)
        if not p:IsValid() or not p.fkv_net.inst or p.fkv.slot.blocked then return end
        local s = p.fkv
        local career, gear = game.career(s)
        local fight, current, maximum = progress(s.run)
        set(p, "career", career)
        set(p, "gear", gear)
        set(p, "quest", journal(s))
        set(p, "team", group(kit.party:get("keepers"), p))
        set(p, "fight", s.run and s.run.eclipse and "蚀 · " .. fight or fight)
        set(p, "current", current)
        set(p, "maximum", maximum)
        set(p, "active", s.run ~= nil)
        set(p, "wallet", ("灯币 %d · 琥珀库存 %d · 胜 %d"):format(s.shop:balance(), s.shop:stock("amber"), s.wins))
        local function cd(id) return math.ceil(s.skills:remaining(id)) end
        local special = s.job:has_skill("balm") and ("甘露 " .. cd("balm"))
            or s.job:has_skill("blaze") and ("灼浪 " .. cd("blaze")) or "未转职"
        set(p, "spells", ("引火 %d · 净身 %d · %s"):format(cd("spark"), cd("soothe"), special))
        if G.GetTime() >= (s.expires or 0) then set(p, "hint", "") end
    end
    commands(game)
    declare("persistence", {
        id = "fkv_keeper", version = 2, protect_load = true, validate = validate, save = save,
        migrations = { [1] = function(data)
            data.rewards = { last = data.wins, pending = {} }
            return data
        end },
        load = function(p, data)
            kit.persistence:load_group(p.fkv, controllers, data, { "wins" })
            game.recalc(p)
            game.refresh(p)
        end,
        on_error = function(p, why)
            print("[fk_vigil] " .. tostring(why))
            set(p, "hint", "存档受保护，暂不可操作")
        end,
    })
    local function death(p)
        kit.dialogue:close(p)
        p.fkv.ready = false
        local run = p.fkv.run
        if run and run.inst ~= p then p.fkv.run, p.fkv.session = nil, nil end
    end
    declare("event", {
        id = "watch", timers = { { interval = .5, fn = game.refresh } },
        listeners = { { event = "death", fn = death } },
    })
    local function attach(p)
        p.fkv_net = kit.network:attach(p, "fkv_watch")
        if not G.TheWorld.ismastersim then return end
        p.fkv = { wins = 0, token = 1 }
        p.fkv.rewards = assert(kit.inventory:ledger(p, { "fkv_heart", "fkv_silk" }))
        game.train(p)
        p.fkv.trial = kit.dungeon:attach(p, "vigil")
        p.fkv.slot = kit.persistence:attach(p, "fkv_keeper")
        kit.event:attach(p, "watch")
        set(p, "token", 1)
        game.refresh(p)
    end
    if game.chain then game.app:hooks():new():set_kind("player"):set_fn(attach):finish()
    else declare("hooks", { kind = "player", fn = attach }) end
end
