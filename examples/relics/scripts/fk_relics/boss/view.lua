-- Reference installed game assets. All actors and indicators are created by the server.
local View = {}
local palette = {
    red = { 1, .08, .01 }, blue = { .08, .62, 1 }, orange = { 1, .38, .02 },
    yellow = { 1, .96, .16 }, purple = { .62, .09, .89 }, green = { .2, 1, .18 },
}

local function temporary(inst)
    inst.persists = false
end

function View.register(app, G, chain)
    local function fx(suffix, dependency, bank, build, animation, ground)
        local effect_prefabs = { dependency }
        local effect_tags = { "FX", "NOCLICK", "NOBLOCK" }
        local function effect_common_init(inst)
            if ground then
                inst.AnimState:SetOrientation(G.ANIM_ORIENTATION.OnGround)
                inst.AnimState:SetLayer(G.LAYER_WORLD_BACKGROUND)
                inst.AnimState:SetSortOrder(5)
            end
            inst.AnimState:SetLightOverride(.85)
        end
        if chain then
            app:prefabs():new()
                :set_prefab_name("fk_archive_" .. suffix):set_prefabs(effect_prefabs):set_bank(bank)
                :set_build(build):set_animation(animation, true):set_tags(effect_tags)
                :set_common_postinit(effect_common_init):set_master_postinit(temporary):finish()
        else
            app:add("prefabs", {
                prefab_name = "fk_archive_" .. suffix, prefabs = effect_prefabs, banks = bank, build = build,
                animation = animation, loop = true, tags = effect_tags, common_postinit = effect_common_init,
                master_postinit = temporary,
            })
        end
    end
    fx("jewel", "redgem", "gems", "gems", "redgem_idle")
    fx("hollow", "tentacle_pillar_hole", "tentaclepillar", "tentacle_pillar", "idle_hole")
    fx("warning", "reticuleaoe", "reticuleaoe", "reticuleaoe", "idle_target_1", true)
    fx("spores", "sporecloud", "sporecloud", "sporecloud", "sporecloud_loop")
    fx("spark", "alterguardian_laser", "alterguardian_laser_hits_sparks",
        "alterguardian_laser_hit_sparks_fx", "hit_1")

    local segment_describe = "击碎一节，让同色的宝石靠在一起。"
    local segment_prefabs = {
        "shadowthrall_centipede_body", "fk_archive_jewel", "deer_ice_burst", "deer_fire_burst",
        "groundpoundring_fx", "collapse_small",
    }
    local segment_tags = { "monster", "hostile", "mech", "fk_archive_segment" }
    local function segment_common_init(inst)
        inst.Transform:SetEightFaced()
        inst.Transform:SetScale(.75, .75, .75)
        G.MakeObstaclePhysics(inst, .64)
    end
    local segment_components = {
        "inspectable",
        { name = "health", init = function(health)
            health:SetMaxHealth(500)
            health.nofadeout = true
        end },
        "combat",
    }
    if chain then
        app:prefabs():new()
            :set_prefab_name("fk_archive_segment"):set_name("棱镜长蜈")
            :set_describe(segment_describe):set_prefabs(segment_prefabs):set_bank("shadow_thrall_centipede_body")
            :set_build("shadow_thrall_centipede_head"):set_animation("idle", true):set_tags(segment_tags)
            :set_common_postinit(segment_common_init):set_component(segment_components)
            :set_master_postinit(temporary):finish()
    else
        app:add("prefabs", {
            prefab_name = "fk_archive_segment", name = "棱镜长蜈", describe = segment_describe,
            prefabs = segment_prefabs, banks = "shadow_thrall_centipede_body",
            build = "shadow_thrall_centipede_head", animation = "idle", loop = true, tags = segment_tags,
            common_postinit = segment_common_init, component = segment_components, master_postinit = temporary,
        })
    end
end

local function place(G, name, x, z, scale)
    local inst = G.SpawnPrefab(name)
    inst.Transform:SetPosition(x, 0, z)
    if scale then inst.Transform:SetScale(scale, scale, scale) end
    return inst
end

function View.hole(G, x, z)
    return place(G, "fk_archive_hollow", x, z, .65)
end

function View.decorate(G, actor, gem)
    local jewel = G.SpawnPrefab("fk_archive_jewel")
    actor.fk_jewel = jewel
    actor:AddChild(jewel)
    jewel.Transform:SetPosition(0, 2, 0)
    jewel.Transform:SetScale(2, 2, 2)
    jewel.AnimState:PlayAnimation(gem .. "gem_idle", true)
    local c = palette[gem]
    actor.AnimState:SetAddColour(c[1] * .28, c[2] * .28, c[3] * .28, 0)
end

function View.hint(actor, highlight)
    local scale = highlight and 3.2 or 2
    actor.fk_jewel.Transform:SetScale(scale, scale, scale)
    actor.fk_jewel.AnimState:SetLightOverride(highlight and 1 or .4)
end

function View.move(actor, point, head)
    actor.Transform:SetPosition(point.x, 0, point.z)
    actor.Transform:SetRotation(point.heading + 180)
    if actor.fk_head ~= head then
        actor.fk_head = head
        actor.AnimState:SetBank(head and "shadow_thrall_centipede_head" or "shadow_thrall_centipede_body")
        actor.AnimState:PlayAnimation("idle", true)
    end
end

function View.mark(G, line, markers)
    local rgb = palette[line.gem]
    for step = 0, 12, 2 do
        local fx = place(G, "fk_archive_warning", line.x + step * line.dx, line.z + step * line.dz, .65)
        fx.AnimState:SetMultColour(rgb[1], rgb[2], rgb[3], .8)
        markers[#markers + 1] = fx
    end
end

function View.strike(G, line, markers)
    local gem = line.gem
    for step = 0, 12, gem == "yellow" and 1 or 2 do
        local x, z = line.x + step * line.dx, line.z + step * line.dz
        if gem == "red" or gem == "blue" then
            place(G, gem == "red" and "deer_fire_burst" or "deer_ice_burst", x, z, .6)
        elseif gem == "orange" then
            if step % 4 == 0 then place(G, "groundpoundring_fx", x, z, .45) end
        elseif gem == "green" then
            markers[#markers + 1] = place(G, "fk_archive_spores", x, z, .5)
        elseif gem == "purple" then
            local shade = place(G, "fk_archive_spores", x, z, .42)
            shade.AnimState:SetMultColour(.35, .02, .55, .95)
            shade:DoTaskInTime(2, shade.Remove)
            markers[#markers + 1] = shade
        else
            local spark = place(G, "fk_archive_spark", x, z, .8)
            spark.AnimState:SetAddColour(1, .85, 0, 0)
            spark:DoTaskInTime(.5, spark.Remove)
            markers[#markers + 1] = spark
        end
    end
end

function View.crumble(G, actor)
    local x, _, z = actor.Transform:GetWorldPosition()
    place(G, "collapse_small", x, z, .7)
end

return View
