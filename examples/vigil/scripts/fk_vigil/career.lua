local jobs = { novice = "拾灯人", warden = "执火人", herbalist = "养灯师" }

local function recalc(p)
    local s = p.fkv
    if s.gear then s.power:set("gear", { add = s.gear:stats().power or 0 }) end
    if s.job then
        s.power:set("job", { add = s.job:stats().power or 0 })
        s.job:sync_skills(s.skills)
    end
end

local function pay(p)
    return p.fkv.shop:spend("amber", 1)
end

local function reputation(p, coins, xp)
    p.fkv.shop:credit(coins)
    p.fkv.job:gain(xp)
end

local function career(s)
    local job, lens = s.job:progress(), s.gear:inspect("lens")
    local xp = job.needed and (job.xp .. "/" .. job.needed) or "满级"
    return ("%s %d级 · %s · 引火 %d"):format(jobs[job.role], job.level, xp, s.power:get()),
        ("灯镜 +%d · 嵌珠 %d/2 · 琥珀 %d"):format(lens.level, #lens.gems, s.shop:count("amber"))
end

return function(game)
    local kit, declare = game.kit, game.declare
    game.career = career
    declare("attribute", { id = "ember", base = 34, min = 1, max = 105 })
    declare("economy", {
        id = "market", coins = 0, refresh = 480,
        goods = { { id = "amber", buy = 6, stock = 4 } },
    })
    declare("equipment", {
        id = "lantern", pay = pay, on_change = recalc,
        items = {
            lens = { slot = "glass", max_level = 4, growth = { power = 4 }, sockets = 2 },
        },
        gems = { sun = { power = 5 }, dew = { healing = 4 } },
    })
    declare("profession", {
        id = "order", xp = { 8, 16, 24, 32, 40 }, start = "novice", on_change = recalc,
        roles = {
            novice = { growth = { power = 2 }, branches = { warden = { level = 2 }, herbalist = { level = 2 } } },
            warden = { base = { power = 6 }, growth = { power = 3 }, skills = { blaze = 2 } },
            herbalist = { base = { healing = 5 }, growth = { power = 2, healing = 1 }, skills = { balm = 2 } },
        },
    })
    declare("quest", {
        id = "kindle", objectives = { { id = "light", event = "fkv_fed" } },
        reward = function(p) reputation(p, 8, 8) end,
    })
    declare("quest", {
        id = "watch", repeatable = true, objectives = { { id = "victory", event = "fkv_won" } },
        reward = function(p) reputation(p, 12, 20) end,
    })
    declare("quest", {
        id = "gather", repeatable = true, objectives = { { id = "dust", event = "fkv_fed", count = 3 } },
        reward = function(p) reputation(p, 6, 6) end,
    })
    declare("buff", {
        id = "gleam", duration = 60, remove_on_death = true,
        on_change = function(p, n) p.fkv.power:set("pastry", { add = n * 12 }) end,
    })
    declare("buff", {
        id = "mend", duration = 12.1, interval = 2, remove_on_death = true,
        on_tick = function(p) if game.alive(p) then p.components.health:DoDelta(3) end end,
    })
    declare("buff", {
        id = "singe", duration = 6, max_stacks = 3, kind = "debuff", remove_on_death = true,
        on_change = function(p, n) p.fkv.power:set("singe", { add = -5 * n }) end,
    })
    function game.train(p)
        local s = p.fkv
        s.power = kit.attribute:attach(p, "ember")
        s.shop = kit.economy:attach(p, "market")
        s.skills = kit.skill:attach(p)
        s.buffs = kit.buff:attach(p)
        s.gear = kit.equipment:attach(p, "lantern")
        s.gear:equip("lens")
        s.job = kit.profession:attach(p, "order")
        for _, id in ipairs({ "kindle", "watch", "gather" }) do
            s[id] = kit.quest:attach(p, id)
            s[id]:accept()
        end
        recalc(p)
    end
    function game.claim(p)
        local count = 0
        for _, id in ipairs({ "kindle", "watch", "gather" }) do
            local quest = p.fkv[id]
            if quest:state() == "ready" and quest:claim() then
                count = count + 1
                if id ~= "kindle" then quest:accept() end
            end
        end
        return count > 0, count > 0 and ("已交付 " .. count .. " 份委托") or "尚无可交付的委托"
    end
    game.recalc = recalc
end
