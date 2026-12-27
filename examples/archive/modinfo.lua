name = "棱镜长蜈 · 档案馆试炼"
description = "在远古档案馆连消宝石，赢取棱镜之心。错过三连会激怒长蜈。\n"
    .. "需启用洞穴，替换原版档案馆蜈蚣。请勿同时启用遗迹回响的长蜈。"
author = "FlintKit contributors"
version = "0.2.1"
api_version = 10
dst_compatible = true
all_clients_require_mod = true
client_only_mod = false
configuration_options = {
    {
        name = "hints", label = "放大可连消的宝石", default = true,
        options = { { description = "开启", data = true }, { description = "关闭", data = false } },
    },
    {
        name = "api_style", label = "示例 API 写法", default = "table",
        options = { { description = "配置表", data = "table" }, { description = "链式", data = "chain" } },
    },
}
