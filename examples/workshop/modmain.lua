local app = require("mdst").new(env):prefab_file("mdst_workshop_items")

-- 依赖游戏里已经安装的燧石外观。模组无需分发任何美术文件。
app:prefabs():new()
    :set_prefab_name("mdst_waystone")
    :set_info("路标石", "下次走到这里就认得路了。")
    :set_prefabs({ "flint" })
    :set_bank("flint")
    :set_build("flint")
    :set_animation("idle")
    :set_inventory_item(nil, "flint")
    :set_common_postinit(function(inst)
        inst.AnimState:SetMultColour(0.25, 1, 0.85, 1)
    end)
    :add_component("stackable", function(stack)
        stack.maxsize = TUNING.STACK_SIZE_SMALLITEM
    end)
    :finish()

app:add("recipes", {
    name = "mdst_waystone",
    ingredients = { { type = "flint", amount = 2 } },
    description = "在岔路口留个记号。",
    config = { image = "flint.tex", numtogive = GetModConfigData("yield_count") or 1 },
    filters = { "REFINE" },
})

app:finish()
