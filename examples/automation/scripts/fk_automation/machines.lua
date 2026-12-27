local production = require("fk_automation.production")
local catalog = require("fk_automation.catalog")
local atlas = "images/fk_steam.xml"
local filter = "FK_STEAM"

local function controls(app, play, G, chain)
    local fields = {
        { name = "status", type = "string" },
        { name = "mode", type = "tinybyte" },
        { name = "progress", type = "byte", default = 0 },
        { name = "pressure", type = "byte", default = 0 },
    }
    local timer = { interval = 2, fn = function(inst) production.tick(G, inst) end }
    local offset = { 0, 1.4, 0 }
    local function available(_, target)
        return target:HasTag("fk_steam_machine")
    end
    local function perform(act)
        if not production.shift(G, act.target) then return false end
        play.effects:play("fk_steam_puff", act.target)
        return true
    end
    if chain then
        app:network():new():set_id("panel"):set_namespace("fk_steam"):set_fields(fields):finish()
        app:event():new():set_id("fk_steam_tick"):add_timer(timer):finish()
        app:effects():new():set_id("fk_steam_puff"):set_prefab("small_puff"):set_offset(offset):finish()
        app:action():new():set_id("fk_steam_shift"):set_label("换档"):set_component("inspectable")
            :set_priority(2):set_distance(2):set_range(4):set_invalid_hold_action(true)
            :set_available(available):set_perform(perform):finish()
    else
        app:add("network", { id = "panel", namespace = "fk_steam", fields = fields })
        app:add("event", { id = "fk_steam_tick", timers = { timer } })
        app:add("effects", { id = "fk_steam_puff", prefab = "small_puff", offset = offset })
        app:add("action", {
            id = "fk_steam_shift", label = "换档", component = "inspectable",
            priority = 2, invalid_hold_action = true, distance = 2, range = 4, available = available, perform = perform,
        })
    end
end

local function save_slot(app, id, spec, chain)
    local defaults = { mode = 1, progress = 0, pressure = 0 }
    local function integer(n, max)
        return type(n) == "number" and n % 1 == 0 and n >= 0 and n <= max
    end
    local function validate(data)
        if not integer(data.mode, #spec.modes) then return false end
        local mode = spec.modes[data.mode]
        return integer(data.progress, mode and mode.seconds or 0)
            and integer(data.pressure, spec.key == "boiler" and 60 or 0)
    end
    if chain then
        app:persistence():new():set_id(id):set_defaults(defaults):set_validate(validate)
            :set_load(production.reset):finish()
    else
        app:add("persistence", { id = id, defaults = defaults, validate = validate, load = production.reset })
    end
end

local function dismantle(inst)
    local box = inst.components.container
    if box then
        box:Close()
        box:DropEverything()
    end
    inst.components.lootdropper:DropLoot()
    inst:Remove()
end

local function setup_replica(inst)
    if inst.replica.container then inst.replica.container:WidgetSetup("shadowchester") end
end

local function machine(app, kit, play, G, chain, spec)
    local id, hub = "fk_steam_" .. spec.key, spec.key == "boiler"
    local tags = { "structure", "fk_steam_machine" }
    local parts = { "inspectable", "workable", "lootdropper" }
    local deps, ingredients = { "small_puff" }, {}
    if hub then
        tags[#tags + 1] = "fk_steam_hub"
        parts[#parts + 1] = "container"
    end
    for _, mode in ipairs(spec.modes) do
        if mode.product then deps[#deps + 1] = mode.product end
    end
    for i, pair in ipairs(spec.recipe) do ingredients[i] = { type = pair[1], amount = pair[2] } end
    local recipe = { placer = id .. "_placer", atlas = atlas, image = id .. ".tex", min_spacing = 2 }
    local filters = { filter, "STRUCTURES" }
    local function common(inst)
        G.MakeObstaclePhysics(inst, .48)
        inst.fk_spec = spec
        inst.fk_panel = kit.network:attach(inst, "panel")
        inst.displaynamefn = production.title
        if hub then
            inst.entity:AddMiniMapEntity()
            inst.MiniMapEntity:SetIcon(id .. ".tex")
            if not G.TheWorld.ismastersim then inst.OnEntityReplicated = setup_replica end
        end
    end
    local function master(inst)
        if hub then inst.components.container:WidgetSetup("shadowchester") end
        inst.fk_store = kit.persistence:attach(inst, id)
        -- 非零初值在 SetPristine 之后写入，确保远端首次可见时也能收到档位。
        production.reset(inst)
        play.event:attach(inst, "fk_steam_tick")
        local work = inst.components.workable
        work:SetWorkAction(G.ACTIONS.HAMMER)
        work:SetWorkLeft(4)
        work:SetOnFinishCallback(dismantle)
    end
    save_slot(app, id, spec, chain)
    if chain then
        app:prefabs():new():set_prefab_name(id):set_info(spec.name, spec.desc):set_prefabs(deps)
            :set_tags(tags):set_bank(id):set_build(id):set_animation("idle", true)
            :set_components(parts):set_common_postinit(common):set_master_postinit(master):finish()
        app:placers():new():set_name(recipe.placer):set_bank(id):set_build(id):set_animation("idle"):finish()
        app:recipes():new():set_name(id):set_ingredients(ingredients):set_tech(spec.tech)
            :set_config(recipe):set_description(spec.desc):set_filters(filters):finish()
    else
        app:add("prefabs", {
            prefab_name = id, name = spec.name, describe = spec.desc, prefabs = deps, tags = tags,
            bank = id, build = id, animation = "idle", loop = true, components = parts,
            common_postinit = common, master_postinit = master,
        })
        app:add("placers", { name = recipe.placer, bank = id, build = id, animation = "idle" })
        app:add("recipes", {
            name = id, ingredients = ingredients, tech = spec.tech,
            config = recipe, description = spec.desc, filters = filters,
        })
    end
end

return function(app, kit, play, G, chain)
    local assets = {
        G.Asset("ATLAS", atlas), G.Asset("IMAGE", "images/fk_steam.tex"),
        G.Asset("ANIM", "anim/ui_chester_shadow_3x4.zip"),
    }
    for _, spec in ipairs(catalog) do
        assets[#assets + 1] = G.Asset("ANIM", "anim/fk_steam_" .. spec.key .. ".zip")
    end
    local title, image = "咔哒蒸汽社", "fk_steam_boiler.tex"
    if chain then
        app:resources():new():set_assets(assets):add_map(atlas):finish()
        app:filters():new():set_name(filter):set_title(title):set_icon(atlas, image, 64):finish()
    else
        app:add("resources", { assets = assets, minimap = { atlas } })
        app:add("filters", { name = filter, title = title, atlas = atlas, image = image, image_size = 64 })
    end
    controls(app, play, G, chain)
    for _, spec in ipairs(catalog) do machine(app, kit, play, G, chain, spec) end
end
