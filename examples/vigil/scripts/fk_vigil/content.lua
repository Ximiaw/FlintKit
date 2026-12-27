local atlas = "images/fkv.xml"
local catalog = {
    { "tower", "守夜灯塔", "右键拨灯。它在等一撮花粉。", "structure" },
    { "flower", "夜灯花", "把黑夜嚼成金子的小家伙。", "plant" },
    { "pollen", "灯花粉", "能填肚子，也能填灯肚子。", "item" },
    { "silk", "翅脉丝", "织进去一点点月光。", "item" },
    { "heart", "蛾后琉璃心", "隔着掌心都能听到振翅声。", "item" },
    { "pie", "流金酥饼", "咬一口，连影子都精神了。", "item" },
    { "soup", "灯盏浓汤", "把一整夜的暖意喝下去。", "item" },
    { "staff", "藏昼杖", "挑着一枚小太阳赶路。", "weapon" },
    { "wrap", "织光绷带", "把伤口和灼痕都裹上。", "item" },
    { "cocoon", "月茧花圃", "太阳落山时，沉睡的花会醒来。", "garden" },
    { "grub", "扑火蛾", "它把我当成了灯芯！", "enemy" },
    { "queen", "吞昼蛾后", "别盯着翅膀上的眼睛。", "enemy" },
    { "wick", "逃走的灯芯", "走近些，让它认得我。", "wick" },
    { "seal", "灼印", "快跑！", "fx" },
}

local dishes = {
    pie = { 12, 50, 25, "VEGGIE", function(_, names, tags)
        return (names.fkv_pollen or 0) >= 2 and (tags.fruit or 0) > 0 and not tags.meat
            and not tags.inedible
    end },
    soup = { 36, 62.5, 5, "MEAT", function(_, names, tags)
        return names.fkv_pollen ~= nil and (tags.meat or 0) >= 1 and (tags.veggie or 0) > 0
            and not tags.inedible and not tags.monster
    end },
}

local function light(inst, radius)
    inst.entity:AddLight()
    inst.Light:SetColour(1, .66, .23)
    inst.Light:SetIntensity(.72)
    inst.Light:SetFalloff(.68)
    inst.Light:SetRadius(radius)
    inst.Light:Enable(false)
end

local function flower(inst)
    local function empty(i) i.AnimState:PlayAnimation("picked", true) end
    local function grown(i) i.AnimState:PlayAnimation("idle", true) end
    local pick = inst.components.pickable
    pick:SetUp("fkv_pollen", 480, 2)
    pick:SetOnPickedFn(empty)
    pick:SetMakeEmptyFn(empty)
    pick:SetOnRegenFn(grown)
    pick.makefullfn = grown
end

local function equipment(G)
    return {
        slot = G.EQUIPSLOTS.HANDS,
        on_equip = function(inst, owner)
            owner.AnimState:OverrideSymbol("swap_object", "fkv_staff", "swap_object")
            owner.AnimState:Show("ARM_carry")
            owner.AnimState:Hide("ARM_normal")
            inst.Light:Enable(true)
            if owner.fkv then owner.fkv.power:set("staff", { add = 10 }) end
        end,
        on_unequip = function(inst, owner)
            owner.AnimState:Hide("ARM_carry")
            owner.AnimState:Show("ARM_normal")
            inst.Light:Enable(false)
            if owner.fkv then owner.fkv.power:remove("staff") end
        end,
    }
end

local function garden(game, inst)
    inst.Light:SetColour(.45, .92, .74)
    inst.Light:Enable(true)
    inst:WatchWorldState("isdusk", function(i, dusk)
        if not dusk then return end
        local x, y, z = i.Transform:GetWorldPosition()
        local plants = game.G.TheSim:FindEntities(x, y, z, 8, { "fkv_nectar" }, { "INLIMBO" })
        local n = 0
        for _, plant in ipairs(plants) do
            if plant.components.pickable and plant.components.pickable:FinishGrowing() then
                game.kit.effects:play("flash", plant)
                n = n + 1
                if n == 3 then break end
            end
        end
    end)
end

local function setup(game, key, group, spec)
    local G = game.G
    if group == "item" or group == "weapon" then
        spec.inventory_item, spec.inventory_item_atlas_name, spec.inventory_item_image = true, atlas, spec.prefab_name
        if group == "weapon" then
            spec.equippable, spec.components = equipment(G), { "weapon", "finiteuses" }
            spec.common_postinit = function(i) light(i, 2.7) end
            spec.master_postinit = function(i)
                i.components.weapon:SetDamage(48)
                i.components.equippable.walkspeedmult = 1.12
                local uses = i.components.finiteuses
                uses:SetMaxUses(180)
                uses:SetUses(180)
                uses:SetOnFinished(i.Remove)
            end
        else
            local food = dishes[key]
            spec.components = { "stackable" }
            if key == "wrap" then table.insert(spec.components, "healer") end
            if food or key == "pollen" then table.insert(spec.components, "edible") end
            if food then table.insert(spec.components, "perishable") end
            spec.master_postinit = function(i)
                i.components.stackable.maxsize = G.TUNING.STACK_SIZE_SMALLITEM
                if key == "wrap" then
                    i.components.healer:SetHealthAmount(32)
                    i.components.healer:SetOnHealFn(function(_, target)
                        if game.alive(target) then target.fkv.buffs:remove("singe") end
                    end)
                end
                local edible = i.components.edible
                if edible then
                    local v = food or { 0, 3, 1, "VEGGIE" }
                    edible.healthvalue, edible.hungervalue, edible.sanityvalue = v[1], v[2], v[3]
                    edible.foodtype = G.FOODTYPE[v[4]]
                end
                if food then
                    i.components.perishable:SetPerishTime(4800)
                    i.components.perishable.onperishreplacement = "spoiled_food"
                    i.components.perishable:StartPerishing()
                    edible:SetOnEatenFn(function(_, p)
                        if game.alive(p) then p.fkv.buffs:apply(key == "pie" and "gleam" or "mend", p) end
                    end)
                end
            end
        end
    elseif group == "enemy" then
        spec.tags = { "fkv_moth", "hostile", "monster" }
        spec.components = { "inspectable", "health", "combat" }
        spec.common_postinit = function(i)
            -- 悬停蛾群可被近战瞄准，但不与地面建筑或角色相互推挤。
            G.MakeFlyingCharacterPhysics(i, 1, key == "queen" and .7 or .3)
            i.Physics:SetCollisionMask(G.COLLISION.GROUND)
            i.entity:AddDynamicShadow()
            i.DynamicShadow:SetSize(key == "queen" and 3 or 1.25, 1)
        end
        spec.master_postinit = function(i)
            i.persists = false
            i.components.health:SetMaxHealth(key == "queen" and 720 or 100)
        end
    elseif group == "fx" then
        spec.tags = { "FX", "NOCLICK" }
        spec.common_postinit = function(i)
            i.AnimState:SetOrientation(G.ANIM_ORIENTATION.OnGround)
            i.AnimState:SetLayer(G.LAYER_BACKGROUND)
            i.AnimState:SetSortOrder(3)
            i.AnimState:SetLightOverride(1)
        end
        spec.master_postinit = function(i) i.persists = false end
    elseif group == "wick" then
        spec.tags = { "NOCLICK" }
        spec.common_postinit = function(i) light(i, 1.6) end
        spec.master_postinit = function(i) i.persists = false i.Light:Enable(true) end
    else
        local tower, plant = group == "structure", group == "plant"
        spec.tags = plant and { "plant", "fkv_nectar" } or { "structure", spec.prefab_name }
        spec.components = { "inspectable", "lootdropper", "workable" }
        if plant then
            spec.prefabs = { "fkv_pollen" }
            table.insert(spec.components, "pickable")
        end
        spec.common_postinit = function(i)
            if group == "garden" then
                G.MakeObstaclePhysics(i, .33)
                light(i, 3)
            elseif tower then
                G.MakeObstaclePhysics(i, .48)
                light(i, 6)
                i.entity:AddMiniMapEntity()
                i.MiniMapEntity:SetIcon("fkv_tower.tex")
            end
        end
        spec.master_postinit = function(i)
            if plant then flower(i) elseif not tower then garden(game, i) end
            local work = i.components.workable
            work:SetWorkAction(plant and G.ACTIONS.DIG or G.ACTIONS.HAMMER)
            work:SetWorkLeft(plant and 1 or 4)
            work:SetOnFinishCallback(function()
                if not plant then i.components.lootdropper:DropLoot()
                else i.components.lootdropper:SpawnLootPrefab("petals") end
                i:Remove()
            end)
        end
    end
end

return function(game)
    local G, declare = game.G, game.declare
    local assets = { G.Asset("ATLAS", atlas), G.Asset("IMAGE", "images/fkv.tex") }
    local icons = {}
    for _, entry in ipairs(catalog) do
        local key, title, desc, group = entry[1], entry[2], entry[3], entry[4]
        local id = "fkv_" .. key
        assets[#assets + 1] = G.Asset("ANIM", "anim/" .. id .. ".zip")
        icons[#icons + 1] = { atlas = atlas, image = id .. ".tex" }
        local spec = { prefab_name = id, name = title, describe = desc, bank = id, build = id,
            animation = "idle", loop = true }
        setup(game, key, group, spec)
        declare("prefabs", spec)
        if group == "enemy" then
            declare("prefabs", {
                prefab_name = id .. "_fall", bank = id, build = id, animation = "fall", loop = false,
                tags = { "FX", "NOCLICK" },
                master_postinit = function(i)
                    i.persists = false
                    i:DoTaskInTime(.8, i.Remove)
                end,
            })
        end
    end
    declare("resources", { assets = assets, minimap = { atlas }, inventory = icons })
    declare("strings", { path = { "CHARACTERS", "GENERIC", "ACTIONFAIL", "FKV_LIGHT", "GENERIC" },
        text = "灯影离我太远了。" })
    declare("filters", { name = "FKV", title = "守夜人", atlas = atlas, image = "fkv_tower.tex", image_size = 64 })
    local function craft(key, desc, costs, category, structure)
        local id, ingredients = "fkv_" .. key, {}
        for i, pair in ipairs(costs) do
            ingredients[i] = { type = pair[1], amount = pair[2], atlas = pair[1]:match("^fkv_") and atlas or nil }
        end
        local cfg = { atlas = atlas, image = id .. ".tex" }
        if structure then
            cfg.placer, cfg.min_spacing = id .. "_placer", 2
            declare("placers", { name = cfg.placer, bank = id, build = id, animation = "idle" })
        end
        if game.chain then
            game.app:recipes():new():set_name(id):set_description(desc):set_ingredients(ingredients)
                :set_config(cfg):add_filter("FKV"):add_filter(category):finish()
        else
            declare("recipes", { name = id, description = desc, ingredients = ingredients, config = cfg,
                filters = { "FKV", category } })
        end
    end
    craft("flower", "种一朵每天产粉的花。", { { "petals", 2 }, { "cutgrass", 2 } }, "STRUCTURES", true)
    craft("tower", "添粉点灯，召集守夜人。", { { "log", 3 }, { "rocks", 3 }, { "twigs", 4 } }, "STRUCTURES", true)
    craft("staff", "携光而行，增强引火。", { { "fkv_heart", 1 }, { "fkv_silk", 2 }, { "goldnugget", 2 } }, "WEAPONS")
    craft("wrap", "治疗并清除灼痕。", { { "fkv_silk", 1 }, { "fkv_pollen", 1 } }, "RESTORATION")
    craft("cocoon", "照亮营地，黄昏催开三朵花。",
        { { "fkv_heart", 1 }, { "fkv_silk", 2 }, { "livinglog", 1 } }, "STRUCTURES", true)
    declare("cooking", { names = { "fkv_pollen" }, tags = { fkv_nectar = 1 }, cancook = false, candry = false })
    for _, key in ipairs({ "pie", "soup" }) do
        local d, id = dishes[key], "fkv_" .. key
        declare("cooking", { cookers = { "cookpot", "portablecookpot" }, recipe = {
            name = id, test = d[5], health = d[1], hunger = d[2], sanity = d[3],
            foodtype = G.FOODTYPE and G.FOODTYPE[d[4]], perishtime = 4800, priority = 35,
            cooktime = 1, overridebuild = id, atlas = atlas, imagename = id,
        } })
    end
end
