local check = require("mdst.check")

local function validate(combat)
    check.type(combat, "table", "combat")
    if combat.mul ~= nil then check.number(combat.mul, "combat.mul", 0) end
    if combat.bonus ~= nil then check.number(combat.bonus, "combat.bonus") end
    if combat.hand ~= nil then check.number(combat.hand, "combat.hand", 0) end
    if combat.frequency ~= nil then
        assert(check.number(combat.frequency, "combat.frequency") > 0, "combat.frequency must be positive")
    end

    local range = combat.range
    if range ~= nil then
        check.type(range, "table", "combat.range")
        check.number(range.attack, "combat.range.attack", 0)
        if range.hit ~= nil then check.number(range.hit, "combat.range.hit", 0) end
    end

    local aoe = combat.aoe
    if aoe ~= nil then
        check.type(aoe, "table", "combat.aoe")
        if aoe.on ~= nil then check.type(aoe.on, "boolean", "combat.aoe.on") end
        if aoe.range ~= nil or aoe.percent ~= nil or aoe.areahitcheck ~= nil then
            check.number(aoe.range, "combat.aoe.range", 0)
        end
        if aoe.percent ~= nil then check.number(aoe.percent, "combat.aoe.percent", 0) end
        if aoe.areahitcheck ~= nil then check.type(aoe.areahitcheck, "function", "combat.aoe.areahitcheck") end
    end
end

-- 只覆盖显式配置的参数，保留原版或其他模组的其余设置。
local function apply(component, c, args)
    local combat = c.combat
    if combat.mul ~= nil then component.damagemultiplier = combat.mul end
    if combat.bonus ~= nil then component.damagebonus = combat.bonus end
    if combat.hand ~= nil then component:SetDefaultDamage(combat.hand) end
    if combat.frequency ~= nil then component:SetAttackPeriod(combat.frequency) end
    if combat.range then
        component:SetRange(combat.range.attack, combat.range.hit or combat.range.attack)
    end

    local aoe = combat.aoe
    if aoe then
        if aoe.range ~= nil then
            local filter
            if aoe.areahitcheck then
                -- DST 传入候选目标在前，攻击者在后。
                filter = function(target, attacker)
                    return aoe.areahitcheck(target, attacker, c, args)
                end
            end
            component:SetAreaDamage(aoe.range, aoe.percent, filter)
        end
        if aoe.on ~= nil then component:EnableAreaDamage(aoe.on) end
    end
end

return { validate = validate, apply = apply }
