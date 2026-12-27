name = "FlintKit | 蛾灯守夜人"
description = "种下夜灯花，唤醒林间旧塔。独自或与三位伙伴穿过蛾潮，夺回被吞下的星火。"
author = "FlintKit"
version = "1.1.0"
api_version = 10
dst_compatible = true
all_clients_require_mod = true
client_only_mod = false
icon_atlas = "modicon.xml"
icon = "modicon.tex"
configuration_options = {
    {
        name = "intensity", label = "守夜难度", default = 1,
        options = {
            { description = "微光 · 伤害减半", data = .5 },
            { description = "长夜 · 标准", data = 1 },
            { description = "无月 · 伤害加半", data = 1.5 },
        },
    },
    {
        name = "api_style", label = "示例 API 写法", default = "table",
        options = { { description = "配置表", data = "table" }, { description = "链式", data = "chain" } },
    },
}
