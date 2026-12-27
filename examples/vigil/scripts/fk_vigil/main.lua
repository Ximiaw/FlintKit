return function(app, G, chain, intensity)
    local kit = require("mdst.gameplay")(app)
    local function merge(group)
        for id, adapter in pairs(group) do kit[id] = adapter end
    end
    merge(require("mdst.foundations")(app))
    merge(require("mdst.adventure")(app))
    kit.regimes = require("mdst.regimes").adapter()
    app:use("regimes", kit.regimes, 24)
    app:use("placers", require("mdst.placers"), 42)

    -- 共用复杂回调。通用声明用 new 接收模板，配方、钩子和面板展示逐字段写法。
    local function declare(name, spec)
        if chain then
            app:module(name):new(spec):finish()
        else
            app:add(name, spec)
        end
    end
    local function alive(p)
        return p and p:IsValid() and p.fkv and p.fkv_net.inst and p.fkv.slot and not p.fkv.slot.blocked
            and p:HasTag("player") and not p:HasTag("playerghost") and not p:HasTag("INLIMBO")
            and p.components.health and not p.components.health:IsDead() and not p.is_teleporting
    end
    local game = { declare = declare, alive = alive, kit = kit, G = G, app = app, chain = chain,
        damage = (intensity == .5 or intensity == 1.5) and intensity or 1 }
    require("fk_vigil.content")(game)
    require("fk_vigil.career")(game)
    require("fk_vigil.battle")(game)
    require("fk_vigil.tower")(game)
    require("fk_vigil.players")(game)
    require("fk_vigil.panel")(game)
end
