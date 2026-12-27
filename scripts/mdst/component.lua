-- 由 DST 按原有路径加载组件及副本。这里只管理当前应用挂载的那一层。
local check = require("mdst.check")
local methods = require("mdst.methods")("id replica prefabs init cleanup", { prefab = "prefabs" })
local Component = {}

-- 供 scripts/components/<id>.lua 和同名 _replica.lua 返回。
function Component.class(construct)
    check.type(construct, "function", "component constructor")
    local class = {}
    class.__index = class
    return setmetatable(class, { __call = function(_, inst)
        local instance = setmetatable({ inst = inst }, class)
        construct(instance, inst)
        return instance
    end })
end

local function bind(adapter, inst, c, comp, owned)
    local previous, raw = comp.OnRemoveFromEntity, rawget(comp, "OnRemoveFromEntity")
    local records = adapter.instances[c.id]
    local record = { comp = comp, owned = owned }
    local function removed(self, ...)
        record.release("component")
        if previous then return previous(self, ...) end
    end
    local function on_remove() record.release("entity") end
    function record.release(reason)
        if records[inst] ~= record then return false end
        records[inst] = nil
        inst:RemoveEventCallback("onremove", on_remove)
        if comp.OnRemoveFromEntity == removed then comp.OnRemoveFromEntity = raw end
        if c.cleanup then c.cleanup(comp, inst, reason) end
        return true
    end
    records[inst] = record
    comp.OnRemoveFromEntity = removed
    inst:ListenForEvent("onremove", on_remove)
    if c.init then
        local ok, err = pcall(c.init, comp, inst)
        if not ok then
            adapter:detach(inst, c.id)
            error(err, 0)
        end
    end
    if records[inst] ~= record then return nil, "removed" end
    return comp
end

function Component.adapter()
    local adapter = { definitions = {}, instances = {}, methods = methods }
    function adapter.prepare(ctx, c)
        ctx:claim("component", check.id(c.id, "component.id"))
        if c.replica ~= nil then check.type(c.replica, "boolean", "component.replica") end
        if c.init ~= nil then check.type(c.init, "function", "component.init") end
        if c.cleanup ~= nil then check.type(c.cleanup, "function", "component.cleanup") end
        if c.prefabs == nil then c.prefabs = {} end
        local seen = {}
        for _, name in ipairs(check.list(c.prefabs, "component.prefabs")) do
            check.id(name, "prefab")
            assert(not seen[name], "duplicate component prefab " .. name)
            seen[name] = true
        end
        local replicate = c.replica and ctx:api("AddReplicableComponent")
        local hook = #c.prefabs > 0 and ctx:api("AddPrefabPostInit")
        return function()
            adapter.ctx, adapter.definitions[c.id] = ctx, c
            adapter.instances[c.id] = setmetatable({}, { __mode = "kv" })
            if replicate then replicate(c.id) end
            for _, name in ipairs(c.prefabs) do hook(name, function(inst) adapter:attach(inst, c.id) end) end
        end
    end
    function adapter:find(inst, id)
        local record = self.instances[id] and self.instances[id][inst]
        return record and record.comp
    end
    function adapter:replica(inst, id)
        local c = assert(self.definitions[id], "unknown component")
        if c.replica and inst and inst:IsValid() and inst.replica then return inst.replica[id] end
    end
    function adapter:attach(inst, id)
        local c = assert(self.definitions[id], "unknown component")
        if not self.ctx:need("TheWorld").ismastersim then return nil, "client" end
        if not inst or not inst:IsValid() then return nil, "invalid" end
        local record = self.instances[id][inst]
        if record then return record.comp end
        local owned = inst.components[id] == nil
        if owned then inst:AddComponent(id) end
        return bind(self, inst, c, assert(inst.components[id], "missing component " .. id), owned)
    end
    function adapter:detach(inst, id)
        local record = self.instances[id] and self.instances[id][inst]
        if not record then return false end
        record.release("detach")
        if record.owned and inst.components[id] == record.comp then inst:RemoveComponent(id) end
        return true
    end
    return adapter
end

return Component
