-- Replace the two ignition paths of the vanilla torch, leaving LIGHT and other lighters intact.
local function can_char(target)
    local c = target.components
    return c.burnable and c.burnable.canlight ~= false and not c.burnable:IsBurning()
        and not (target:HasTag("INLIMBO") or target:HasTag("structure") or target:HasTag("irreplaceable"))
        and not (c.health or c.container or c.occupiable or c.spawner or c.childspawner)
        and (c.inventoryitem or target:HasTag("tree") or target:HasTag("plant"))
end

local function smother(G, target)
    if not target or not target:IsValid() or not target.components.burnable then return end
    local state = G.TheWorld.fk_regime_state
    G.SpawnPrefab("shadow_puff").Transform:SetPosition(target.Transform:GetWorldPosition())
    if not can_char(target) or target.fk_charring then return end
    target.fk_charring = true
    target:DoTaskInTime(.7, function(item)
        item.fk_charring = nil
        if G.TheWorld.fk_regime_state ~= state or not can_char(item) then return end
        local wood = item:HasTag("tree") or item.prefab == "log" or item.prefab == "boards"
        local result = G.SpawnPrefab(wood and "charcoal" or "ash")
        result.Transform:SetPosition(item.Transform:GetWorldPosition())
        local stack = item.components.stackable
        if stack and stack:StackSize() > 1 then
            stack:Get(1):Remove()
        else
            item:Remove()
        end
    end)
end

return function(app, G, chain)
    local function hook_callback(inst)
        local lighter, weapon = inst.components.lighter, inst.components.weapon
        if lighter then
            local light = lighter.Light
            lighter.Light = function(self, target, ...)
                if G.TheWorld.fk_regime == "frost" then return smother(G, target) end
                return light(self, target, ...)
            end
        end
        if weapon and weapon.onattack then
            local attack = weapon.onattack
            weapon:SetOnAttack(function(item, attacker, target, ...)
                if G.TheWorld.fk_regime == "frost" then return smother(G, target) end
                return attack(item, attacker, target, ...)
            end)
        end
    end
    if chain then
        app:hooks():new():set_kind("prefab"):set_target("torch"):set_side("master"):set_fn(hook_callback):finish()
    else
        app:add("hooks", { kind = "prefab", target = "torch", side = "master", fn = hook_callback })
    end
end
