name = "FlintKit | 共鸣训练场"
description = "在独立测试世界练习叠层、护盾和阶段战斗。点击左上角训练按钮召唤晶柱，再次点击释放共鸣。"
author = "FlintKit contributors"
version = "0.2.0"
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
