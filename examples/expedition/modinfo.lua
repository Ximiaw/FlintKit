name = "FlintKit | 星火远征"
description = "在新地表世界探索星砂林地，接取委托，交易星砂，培养职业与套装，挑战双室遗迹。请用独立测试存档。"
author = "FlintKit contributors"
version = "0.2.1"
api_version = 10
dst_compatible = true
all_clients_require_mod = true
client_only_mod = false
configuration_options = {
    {
        name = "api_style", label = "示例 API 写法", default = "table",
        options = { { description = "配置表", data = "table" }, { description = "链式", data = "chain" } },
    },
}
