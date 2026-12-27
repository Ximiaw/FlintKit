name = "FlintKit | 遗迹回响"
description = "档案馆的宝石长虫与地表七种献祭。用燧石解除祭坛效果。建议在独立测试存档体验。"
author = "FlintKit contributors"
version = "0.2.1"
api_version = 10
dst_compatible = true
all_clients_require_mod = true
client_only_mod = false
local toggle = {
    { description = "开启", data = true },
    { description = "关闭", data = false },
}
configuration_options = {
    { name = "boss", label = "档案馆长节蜈蚣", options = toggle, default = true },
    { name = "hints", label = "放大可连消的宝石", options = toggle, default = true },
    { name = "rituals", label = "地表献祭", options = toggle, default = true },
    {
        name = "api_style", label = "示例 API 写法", default = "table",
        options = { { description = "配置表", data = "table" }, { description = "链式", data = "chain" } },
    },
}
