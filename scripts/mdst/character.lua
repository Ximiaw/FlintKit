local check = require("mdst.check")
local methods = require("mdst.character.methods")
local combat = require("mdst.character.combat")
local prepare_items = require("mdst.character.items")
local prepare_skin = require("mdst.character.skin")

local profile_keys = {
    title = "CHARACTER_TITLES",
    description = "CHARACTER_DESCRIPTIONS",
    quote = "CHARACTER_QUOTES",
    aboutme = "CHARACTER_ABOUTME",
    survivability = "CHARACTER_SURVIVABILITY",
}

local function validate(ctx, c)
    check.id(c.name, "name")
    ctx:claim("prefab", c.name)
    if c.gender ~= nil then check.string(c.gender, "gender") end
    if c.modes ~= nil then check.type(c.modes, "table", "modes") end
    if c.monicker ~= nil then check.string(c.monicker, "monicker") end
    if c.profile ~= nil then
        for key, value in pairs(check.type(c.profile, "table", "profile")) do
            assert(profile_keys[key], "unknown profile field: " .. tostring(key))
            check.string(value, "profile." .. key)
        end
    end
    if c.tags ~= nil then
        for i, tag in ipairs(check.list(c.tags, "tags")) do
            check.string(tag, "tags[" .. i .. "]")
        end
    end
    if c.assets ~= nil then check.list(c.assets, "assets") end
    if c.player_assets ~= nil then check.list(c.player_assets, "player_assets") end
    if c.mini_map_icon ~= nil then
        check.string(c.mini_map_icon, "mini_map_icon")
        ctx:api("AddMinimapAtlas")
    end
    if c.icon ~= nil then check.string(c.icon, "icon") end
    if c.ghost_speed_mul ~= nil then check.number(c.ghost_speed_mul, "ghost_speed_mul", 0) end
    if c.combat ~= nil then combat.validate(c.combat) end
    for _, key in ipairs({ "player_common_postinit", "player_master_postinit" }) do
        if c[key] ~= nil then check.type(c[key], "function", key) end
    end
end

local function status_for(c, tuning)
    if c.status ~= nil then check.type(c.status, "table", "status") end
    local status = {}
    for _, key in ipairs({ "health", "hunger", "sanity" }) do
        local value = c.status and c.status[key]
        if value == nil then value = tuning["WILSON_" .. key:upper()] end
        assert(check.number(value, "status." .. key) > 0, "status." .. key .. " must be positive")
        status[key] = value
    end
    return status
end

-- 在 master_postinit 订阅一次。读档恢复幽灵时 player_common 也会触发事件。
local function ghost_speed(inst, name, mul)
    local key = "mdst_ghost_" .. name
    local function ghost()
        inst.components.locomotor:SetExternalSpeedMultiplier(inst, key, mul)
    end
    local function human()
        inst.components.locomotor:RemoveExternalSpeedMultiplier(inst, key)
    end
    inst:ListenForEvent("ms_becameghost", ghost)
    inst:ListenForEvent("ms_respawnedfromghost", human)
    if inst:HasTag("playerghost") then ghost() end
end

local function prepare(ctx, c)
    validate(ctx, c)
    local tuning = check.type(ctx:need("TUNING"), "table", "TUNING")
    local status = status_for(c, tuning)
    local prefabs, register_items, apply_items = prepare_items(ctx, c, tuning)
    local register_skin = prepare_skin(ctx, c)
    local register = ctx:registrar()
    local add_character = ctx:api("AddModCharacter")
    local make_player = check.type(ctx:module("prefabs/player_common"), "function", "prefabs/player_common")

    local function common(inst)
        if c.mini_map_icon or c.icon then
            inst.MiniMapEntity:SetIcon(c.icon or (c.name .. ".png"))
        end
        inst:AddTag(c.name)
        for _, tag in ipairs(c.tags or {}) do inst:AddTag(tag) end
        if c.player_common_postinit then c.player_common_postinit(inst, c, ctx.args) end
    end

    local function master(inst)
        local components = inst.components
        components.health:SetMaxHealth(status.health)
        components.hunger:SetMax(status.hunger)
        components.sanity:SetMax(status.sanity)
        if c.combat then combat.apply(components.combat, c, ctx.args) end
        apply_items(inst)
        if c.ghost_speed_mul then ghost_speed(inst, c.name, c.ghost_speed_mul) end
        if c.player_master_postinit then c.player_master_postinit(inst, c, ctx.args) end
    end

    local id, display = c.name:upper(), c.monicker or c.name
    local labels = {
        ctx:text({ "NAMES", id }, display),
        ctx:text({ "CHARACTER_NAMES", c.name }, display),
    }
    for key, value in pairs(c.profile or {}) do
        labels[#labels + 1] = ctx:text({ profile_keys[key], c.name }, value)
    end

    return function()
        for _, write in ipairs(labels) do write() end
        for key, value in pairs(status) do tuning[id .. "_" .. key:upper()] = value end
        register_items()
        if c.assets then ctx:assets(c.assets) end
        if c.mini_map_icon then ctx:minimap(c.mini_map_icon) end
        register(make_player(c.name, prefabs, c.player_assets, common, master))
        if register_skin then register_skin(register) end
        add_character(c.name, c.gender or "NEUTRAL", c.modes)
    end
end

return {
    methods = methods, prepare = prepare,
    config_fields = "name gender modes monicker profile status start_items start_items_by_mode tags assets "
        .. "player_assets player_prefabs player_common_postinit player_master_postinit ghost_speed_mul "
        .. "combat skin mini_map_icon icon",
}
