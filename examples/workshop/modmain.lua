local app = require("mdst").new(env):prefab_file("mdst_workshop_items")
local options = { image = "flint.tex", numtogive = GetModConfigData("yield_count") or 1 }

-- 两种写法共用动画和组件回调，只注册一次路标石。
local function tint(inst)
    inst.AnimState:SetMultColour(0.25, 1, 0.85, 1)
end

local function stackable(stack)
    stack.maxsize = TUNING.STACK_SIZE_SMALLITEM
end

if GetModConfigData("api_style") == "chain" then
    app:prefabs():new()
        :set_prefab_name("mdst_waystone")
        :set_info("路标石", "下次走到这里就认得路了。")
        :add_prefab("flint")
        :set_bank("flint"):set_build("flint"):set_animation("idle")
        :set_inventory_item(nil, "flint")
        :set_common_postinit(tint)
        :add_component("stackable", stackable)
        :finish()

    app:recipes():new()
        :set_name("mdst_waystone")
        :add_ingredient("flint", 2)
        :set_description("在岔路口留个记号。")
        :set_config(options)
        :add_filter("REFINE")
        :finish()
else
    app:add("prefabs", {
        prefab_name = "mdst_waystone", name = "路标石", describe = "下次走到这里就认得路了。",
        prefabs = { "flint" }, bank = "flint", build = "flint", animation = "idle",
        inventory_item = true, inventory_item_image = "flint",
        common_postinit = tint,
        components = { { name = "stackable", init = stackable } },
    })
    app:add("recipes", {
        name = "mdst_waystone",
        ingredients = { { type = "flint", amount = 2 } },
        description = "在岔路口留个记号。",
        config = options, filters = { "REFINE" },
    })
end

app:finish()
