-- 两端都收集右键动作。直接使用原版短动作，预测动画与真正的交互分开执行。
return function(app, kit, chain, activate)
    local function available(_, target)
        return target:HasTag("fk_beacon")
    end
    local function perform(act)
        if not activate(act.doer, act.target) then return false end
        kit.effects:play("fk_beacon_smoke", act.target)
        return true
    end
    local offset = { 0, 1, 0 }
    if chain then
        app:effects():new():set_id("fk_beacon_smoke"):set_prefab("small_puff"):set_offset(offset):finish()
        app:action():new():set_id("fk_beacon_talk"):set_label("问询"):set_kind("SCENE")
            :set_component("inspectable"):set_right(true):set_priority(3):set_distance(2):set_range(4)
            :set_available(available):set_perform(perform):set_graphs({}):finish()
    else
        app:add("effects", { id = "fk_beacon_smoke", prefab = "small_puff", offset = offset })
        app:add("action", {
            id = "fk_beacon_talk", label = "问询", kind = "SCENE", component = "inspectable",
            right = true, priority = 3, distance = 2, range = 4,
            available = available, perform = perform, graphs = {},
        })
    end
    for _, graph in ipairs({ "wilson", "wilson_client" }) do
        local handler = { action = "fk_beacon_talk", state = "doshortaction" }
        if chain then
            app:stategraph():new():set_graph(graph):add_handler(handler):finish()
        else
            app:add("stategraph", { graph = graph, handlers = { handler } })
        end
    end
end
