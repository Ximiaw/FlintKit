-- 只描述配置。嵌套表采用写时复制，避免污染 :new(template) 的共享模板。
local check = require("mdst.check")
local methods = {}

local function copy(t, label)
    local result = {}
    if t ~= nil then
        for k, v in pairs(check.type(t, "table", label)) do
            result[k] = v
        end
    end
    return result
end

local function edit(parent, key)
    parent[key] = copy(parent[key], key)
    return parent[key]
end

local function setter(key, section)
    return function(self, value)
        local target = section and edit(self.config, section) or self.config
        target[key] = value
        return self
    end
end

methods.set_monicker = setter("monicker")
methods.set_profile = setter("profile")
methods.set_start_items = setter("start_items")
methods.set_start_items_by_mode = setter("start_items_by_mode")
methods.set_tags = setter("tags")
methods.set_assets = setter("assets")
methods.set_player_assets = setter("player_assets")
methods.set_player_prefabs = setter("player_prefabs")
methods.set_player_common_postinit = setter("player_common_postinit")
methods.set_player_master_postinit = setter("player_master_postinit")
methods.set_ghost_speed_mul = setter("ghost_speed_mul")
methods.set_combat_mul = setter("mul", "combat")
methods.set_combat_bonus = setter("bonus", "combat")
methods.set_combat_hand = setter("hand", "combat")
methods.set_combat_frequency = setter("frequency", "combat")
methods.set_skin_assets = setter("assets", "skin")
methods.set_skin_tags = setter("tags", "skin")
methods.set_skin_base_prefab = setter("base_prefab", "skin")
methods.set_skip_item_gen = setter("skip_item_gen", "skin")
methods.set_skip_giftable_gen = setter("skip_giftable_gen", "skin")

function methods:set_info(name, gender, modes)
    local c = self.config
    c.name, c.gender, c.modes = name, gender, modes
    return self
end

function methods:set_status(health, hunger, sanity)
    self.config.status = { health = health, hunger = hunger, sanity = sanity }
    return self
end

function methods:set_mini_map_icon(atlas, icon)
    self.config.mini_map_icon = atlas
    self.config.icon = icon
    return self
end

function methods:set_combat_range(attack, hit)
    edit(self.config, "combat").range = { attack = attack, hit = hit }
    return self
end

function methods:set_aoe_enable(on)
    edit(edit(self.config, "combat"), "aoe").on = on
    return self
end

function methods:set_combat_aoe(range, percent, area_hit_check)
    local aoe = edit(edit(self.config, "combat"), "aoe")
    aoe.range, aoe.percent, aoe.areahitcheck = range, percent, area_hit_check
    return self
end

function methods:set_skin(skins, append)
    local skin = edit(self.config, "skin")
    local target = append and edit(skin, "skins") or {}
    for key, value in pairs(check.type(skins, "table", "skins")) do
        target[key] = value
    end
    skin.skins = target
    return self
end

function methods:set_skin_normal(build)
    return self:set_skin({ normal_skin = build }, true)
end

function methods:set_skin_ghost(build)
    return self:set_skin({ ghost_skin = build }, true)
end

return methods
