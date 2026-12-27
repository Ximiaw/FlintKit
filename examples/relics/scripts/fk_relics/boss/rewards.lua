local Rewards = {}

function Rewards.register(app, G, chain)
    local describe = "长蜈沉睡，心跳依旧。佩戴后移速提高 10%，每分钟恢复 3 点理智。"
    local prefabs = { "yellowamulet" }
    local function common_init(inst)
        inst.AnimState:SetMultColour(.62, 1, 1, 1)
    end
    local equippable = {
        slot = G.EQUIPSLOTS.BODY,
        on_equip = function(_, owner)
            owner.AnimState:OverrideSymbol("swap_body", "torso_amulets", "yellowamulet")
        end,
        on_unequip = function(_, owner) owner.AnimState:ClearOverrideSymbol("swap_body") end,
    }
    local components = {
        { name = "equippable", init = function(equip)
            equip.walkspeedmult = 1.10
            equip.dapperness = 3 / 60
        end },
    }
    if chain then
        app:prefabs():new()
            :set_prefab_name("fk_archive_heart"):set_name("棱镜之心"):set_describe(describe)
            :set_prefabs(prefabs):set_inventory_item(nil, "yellowamulet"):set_bank("amulets"):set_build("amulets")
            :set_animation("yellowamulet"):set_common_postinit(common_init)
            :set_equippable(equippable.slot, equippable.on_equip, equippable.on_unequip):set_components(components)
            :finish()
    else
        app:add("prefabs", {
            prefab_name = "fk_archive_heart", name = "棱镜之心", describe = describe, prefabs = prefabs,
            inventory_item = true, inventory_item_image = "yellowamulet",
            bank = "amulets", build = "amulets",
            animation = "yellowamulet", common_postinit = common_init, equippable = equippable,
            components = components,
        })
    end
end

-- Custom worlds can place a puzzle near a chasm. Search from the intended spot outwards.
local function landing(arena, angle)
    local map = arena.G.TheWorld.Map
    for radius = 2, 12, 2 do
        for step = 0, 15 do
            local direction = angle + step * math.pi / 8
            local x = arena.x + radius * math.cos(direction)
            local z = arena.z + radius * math.sin(direction)
            if map:IsPassableAtPoint(x, 0, z) then return x, 0, z end
        end
    end
    return arena.x, 0, arena.z
end

function Rewards.drop(arena, stages, won)
    local items = arena.trial:loot(stages, won)
    for i, name in ipairs(items) do
        local angle = 2 * math.pi * i / #items
        arena.G.SpawnPrefab(name).Transform:SetPosition(landing(arena, angle))
    end
end

return Rewards
