-- Prefab registration and the two phases of a DST entity constructor.
local check = require("mdst.check")
local entity_fields = {
    "tags", "transform", "anim_state", "network", "sound_emitter", "banks", "build",
    "animation", "loop", "inventory_item", "inventory_item_atlas_name", "inventory_item_image",
    "equippable", "component", "common_postinit", "master_postinit",
}

local methods = require("mdst.methods")(
    "prefab_name assets prefabs tags transform anim_state network sound_emitter banks build "
        .. "inventory_item_atlas_name common_postinit master_postinit name describe loop",
    { asset = "assets", prefab = "prefabs", tag = "tags" }
)

methods.set_bank = methods.set_banks
methods.set_fn = methods.set_master_postinit

function methods:set_factory(fn)
    self.config.fn = fn
    return self
end

function methods:set_info(name, describe)
    self.config.name, self.config.describe = name, describe
    return self
end

function methods:set_animation(name, loop)
    self.config.animation, self.config.loop = name, loop
    return self
end

function methods:set_inventory_item(atlas, image)
    self.config.inventory_item = true
    self.config.inventory_item_atlas_name = atlas
    self.config.inventory_item_image = image
    return self
end

function methods:set_equippable(slot, on_equip, on_unequip)
    self.config.equippable = { slot = slot, on_equip = on_equip, on_unequip = on_unequip }
    return self
end

-- The legacy setter appends. Copy both lists so caller-owned declarations stay intact.
function methods:set_component(entries)
    if type(entries) == "string" then entries = { entries } end
    local list = {}
    local function append(source)
        for _, entry in ipairs(check.list(source, "component")) do
            list[#list + 1] = entry
        end
    end
    if self.config.component ~= nil then append(self.config.component) end
    append(entries)
    self.config.component = list
    return self
end

function methods:add_component(name, init)
    return self:set_component({ { name = name, init = init } })
end

local function optional_type(value, kind, label)
    if value ~= nil then check.type(value, kind, label) end
end

local function validate_entity(c)
    for _, key in ipairs({ "transform", "anim_state", "sound_emitter", "network", "loop", "inventory_item" }) do
        optional_type(c[key], "boolean", key)
    end
    for _, key in ipairs({ "banks", "build", "animation", "inventory_item_atlas_name", "inventory_item_image" }) do
        if c[key] ~= nil then check.string(c[key], key) end
    end
    assert(c.anim_state ~= false or not (c.banks or c.build or c.animation),
        "anim_state is required for banks, build or animation")
    assert(c.loop == nil or c.animation, "loop requires animation")
    if c.tags ~= nil then
        for i, tag in ipairs(check.list(c.tags, "tags")) do
            check.string(tag, "tags[" .. i .. "]")
        end
    end
    optional_type(c.common_postinit, "function", "common_postinit")
    optional_type(c.master_postinit, "function", "master_postinit")

    local equip = c.equippable
    if equip ~= nil then
        check.type(equip, "table", "equippable")
        if equip.slot ~= nil then check.string(equip.slot, "equippable.slot") end
        optional_type(equip.on_equip, "function", "equippable.on_equip")
        optional_type(equip.on_unequip, "function", "equippable.on_unequip")
    end
end

local function component_list(c)
    local list, seen = {}, {}
    if c.component ~= nil then
        for i, entry in ipairs(check.list(c.component, "component")) do
            local label = "component[" .. i .. "]"
            if type(entry) == "string" then entry = { name = entry } end
            check.type(entry, "table", label)
            local name = check.id(entry.name, label .. ".name")
            optional_type(entry.init, "function", label .. ".init")
            assert(not seen[name], "duplicate component: " .. name)
            seen[name] = true
            list[i] = entry
        end
    end
    return list
end

-- Equippable callbacks keep the native DST signature, including extra arguments.
local function setup_item(inst, c)
    local components = inst.components
    if c.inventory_item or c.equippable then
        if not components.inspectable then inst:AddComponent("inspectable") end
    end
    if c.inventory_item or c.equippable or c.inventory_item_atlas_name or c.inventory_item_image then
        if not components.inventoryitem then inst:AddComponent("inventoryitem") end
        if c.inventory_item_atlas_name then components.inventoryitem.atlasname = c.inventory_item_atlas_name end
        if c.inventory_item_image then components.inventoryitem.imagename = c.inventory_item_image end
    end

    local equip = c.equippable
    if equip then
        if not components.equippable then inst:AddComponent("equippable") end
        local component = components.equippable
        if equip.slot then component.equipslot = equip.slot end
        if equip.on_equip then component:SetOnEquip(equip.on_equip) end
        if equip.on_unequip then component:SetOnUnequip(equip.on_unequip) end
    end
end

local function constructor(ctx, c)
    validate_entity(c)
    local list = component_list(c)
    local physics
    if c.inventory_item or c.equippable then
        assert(c.transform ~= false, "inventory items require transform")
        assert(c.inventory_item ~= false, "equippable requires inventory_item")
        physics = ctx:api("MakeInventoryPhysics")
    end
    local create = ctx:api("CreateEntity")
    return function()
        local inst = create()
        local entity = inst.entity
        if c.transform ~= false then entity:AddTransform() end
        if c.anim_state ~= false then entity:AddAnimState() end
        if c.sound_emitter then entity:AddSoundEmitter() end
        if c.network ~= false then entity:AddNetwork() end
        if physics then physics(inst) end

        if c.banks then inst.AnimState:SetBank(c.banks) end
        if c.build then inst.AnimState:SetBuild(c.build) end
        if c.animation then inst.AnimState:PlayAnimation(c.animation, c.loop == true) end
        for _, tag in ipairs(c.tags or {}) do inst:AddTag(tag) end
        if c.common_postinit then c.common_postinit(inst, c, ctx.args) end
        if c.network ~= false then entity:SetPristine() end

        -- The world does not exist at mod registration time and can change between spawns.
        if not ctx:need("TheWorld").ismastersim then return inst end

        setup_item(inst, c)
        for _, entry in ipairs(list) do
            if not inst.components[entry.name] then inst:AddComponent(entry.name) end
            if entry.init then entry.init(inst.components[entry.name], inst, c, ctx.args) end
        end
        if c.master_postinit then c.master_postinit(inst, c, ctx.args) end
        return inst
    end
end

local function prepare(ctx, c)
    local id = check.id(c.prefab_name, "prefab_name")
    ctx:claim("prefab", id)
    if c.name ~= nil then check.string(c.name, "name") end
    if c.describe ~= nil then check.string(c.describe, "describe") end
    local string_key = string.upper(id)
    local name = c.name and ctx:text({ "NAMES", string_key }, c.name)
    local description = c.describe and ctx:text({ "CHARACTERS", "GENERIC", "DESCRIBE", string_key }, c.describe)
    if c.assets ~= nil then check.list(c.assets, "assets") end
    if c.prefabs ~= nil then
        for i, prefab in ipairs(check.list(c.prefabs, "prefabs")) do
            check.string(prefab, "prefabs[" .. i .. "]")
        end
    end

    local prefab = ctx:api("Prefab")
    local register = ctx:registrar()
    local factory = c.fn
    if factory ~= nil then
        -- A raw factory from :new({fn = ...}) owns the entire spawn lifecycle.
        check.type(factory, "function", "fn")
        for _, key in ipairs(entity_fields) do
            assert(c[key] == nil, "fn cannot be combined with " .. key)
        end
    else
        factory = constructor(ctx, c)
    end

    return function()
        if name then name() end
        if description then description() end
        register(prefab(id, factory, c.assets, c.prefabs))
    end
end

return {
    methods = methods, prepare = prepare,
    config_fields = "prefab_name name describe assets prefabs fn " .. table.concat(entity_fields, " "),
}
