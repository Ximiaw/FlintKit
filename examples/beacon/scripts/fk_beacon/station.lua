return function(app, G, chain)
    local bank, name = "sign_home", "烽火驿站"
    local info, desc = "右键问询，交换物资或召集旅伴。", "换取燧石，招募旅伴。"
    local tags, deps = { "structure", "fk_beacon" }, { "homesign", "small_puff", "flint" }
    local parts = { "inspectable", "workable", "lootdropper" }
    local config = { placer = "fk_beacon_placer", image = "homesign.tex" }
    local function common(inst)
        G.MakeObstaclePhysics(inst, .35)
        inst.AnimState:SetMultColour(1, .68, .32, 1)
    end
    local function master(inst)
        local work = inst.components.workable
        work:SetWorkAction(G.ACTIONS.HAMMER)
        work:SetWorkLeft(3)
        work:SetOnFinishCallback(function()
            inst.components.lootdropper:DropLoot()
            inst:Remove()
        end)
    end
    if chain then
        app:prefabs():new():set_prefab_name("fk_beacon"):set_info(name, info):set_prefabs(deps)
            :set_tags(tags):set_bank(bank):set_build(bank):set_animation("idle")
            :set_components(parts):set_common_postinit(common):set_master_postinit(master):finish()
        app:placers():new():set_name("fk_beacon_placer"):set_bank(bank):set_build(bank):set_animation("idle"):finish()
        app:recipes():new():set_name("fk_beacon"):add_ingredient("twigs", 2)
            :set_config(config):set_description(desc):add_filter("STRUCTURES"):finish()
    else
        app:add("prefabs", {
            prefab_name = "fk_beacon", name = name, describe = info, prefabs = deps, tags = tags,
            bank = bank, build = bank, animation = "idle", components = parts,
            common_postinit = common, master_postinit = master,
        })
        app:add("placers", { name = "fk_beacon_placer", bank = bank, build = bank, animation = "idle" })
        app:add("recipes", {
            name = "fk_beacon", ingredients = { { type = "twigs", amount = 2 } },
            config = config, description = desc, filters = { "STRUCTURES" },
        })
    end
end
