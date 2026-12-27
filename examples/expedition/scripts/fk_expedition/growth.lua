local function power(player)
    local gear = player.fk_gear and player.fk_gear:stats().power or 0
    local career = player.fk_career and player.fk_career:stats().power or 0
    player.fk_power = math.max(0, math.min(30, gear + career))
end

local function spend(player)
    if player.fk_spend(1) then return true end
    return false, "星砂不足"
end

return function(app, kit, G, chain)
    local equipment_affixes = { keen = { power = 1 } }
    local equipment_gems = { spark = { power = 2 } }
    local equipment_sets = { dawn = { [2] = { power = 1 } } }
    local equipment_items = {
        blade = {
            slot = "weapon", stats = { power = 3 }, set = "dawn", affixes = { "keen" },
            max_level = 3, growth = { power = 2 }, sockets = 2,
        },
        cloak = { slot = "mantle", stats = { power = 1 }, set = "dawn" },
    }

    local profession_xp = { 10, 15, 20, 25 }
    local profession_roles = {
        pupil = {
            growth = { power = 1 }, skills = { attune = 2 },
            branches = { keeper = { level = 2, skill = "attune" } },
        },
        keeper = { base = { power = 2 }, growth = { power = 3 }, skills = { attune = 2 } },
    }

    if chain then
        app:equipment():new()
            :set_id("expedition"):set_pay(spend):set_on_change(power)
            :set_affixes(equipment_affixes):set_gems(equipment_gems):set_sets(equipment_sets)
            :set_items(equipment_items):finish()
        app:profession():new()
            :set_id("expedition"):set_start("pupil"):set_xp(profession_xp):set_on_change(power)
            :set_roles(profession_roles):finish()
    else
        app:add("equipment", {
            id = "expedition", pay = spend, on_change = power, affixes = equipment_affixes, gems = equipment_gems,
            sets = equipment_sets, items = equipment_items,
        })
        app:add("profession", {
            id = "expedition", start = "pupil", xp = profession_xp, on_change = power, roles = profession_roles,
        })
    end

    local api = {}
    function api.init(player)
        if not G.TheWorld.ismastersim then return end
        player.fk_gear = kit.equipment:attach(player, "expedition")
        player.fk_career = kit.profession:attach(player, "expedition")
        player.fk_xp = function(n) return api.xp(player, n) end
        power(player)
    end

    function api.equip(player)
        local gear = player.fk_gear
        if gear:equipped("weapon") then
            gear:unequip("weapon")
            gear:unequip("mantle")
            return true, "已卸下晨星套装"
        end
        gear:equip("blade")
        gear:equip("cloak")
        return true, "已穿戴晨星套装"
    end

    function api.upgrade(player)
        local ok, result = player.fk_gear:upgrade("weapon")
        if ok then return true, "晨星剑强化至 +" .. result end
        if result == "empty" then return false, "请先穿戴晨星套装" end
        if result == "max_level" then return false, "晨星剑已满级" end
        return false, result
    end

    function api.socket(player)
        local ok, reason = player.fk_gear:socket("weapon", "spark")
        if ok then return true, "已镶嵌星火晶石" end
        if reason == "empty" then return false, "请先穿戴晨星套装" end
        if reason == "full" then return false, "剑上已嵌满晶石" end
        return false, reason
    end

    function api.promote(player)
        local ok, reason = player.fk_career:promote("keeper")
        if ok then return true, "已转职为守星者" end
        if reason == "branch" then return false, "已是守星者" end
        return false, "学徒达到 2 级后可转职"
    end

    function api.xp(player, n)
        local ok, gained = player.fk_career:gain(n)
        if not ok then return false, "已达等级上限" end
        if gained > 0 then return true, "升至 " .. player.fk_career:progress().level .. " 级" end
        return true, "经验 +" .. n
    end

    function api.train(player)
        return api.xp(player, 5)
    end

    function api.status(player)
        local progress = player.fk_career:progress()
        local job = progress.role == "pupil" and "学徒" or "守星者"
        local xp = progress.needed and (progress.xp .. "/" .. progress.needed) or "满级"
        local blade = player.fk_gear:inspect("blade")
        local gear = player.fk_gear:equipped("weapon") and ("剑+" .. blade.level .. " 晶" .. #blade.gems) or "未装备"
        return ("%s%d级 %s · %s · 战力+%d"):format(job, progress.level, xp, gear, player.fk_power)
    end

    function api.save(player)
        return { gear = player.fk_gear:save(), career = player.fk_career:save() }
    end

    function api.load(player, data)
        player.fk_gear:load(data.gear)
        player.fk_career:load(data.career)
        power(player)
    end
    return api
end
