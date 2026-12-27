name = "FlintKit | 彩石工坊"
description = "用两块燧石制作一枚青色路标石，丢在地上标记路线。"
author = "FlintKit contributors"
version = "1.0.1"
api_version = 10
dst_compatible = true
all_clients_require_mod = true
client_only_mod = false
configuration_options = {
    {
        name = "yield_count",
        label = "每次制作数量",
        options = {
            { description = "一枚", data = 1 },
            { description = "两枚", data = 2 },
        },
        default = 1,
    },
    {
        name = "api_style", label = "示例 API 写法", default = "table",
        options = { { description = "配置表", data = "table" }, { description = "链式", data = "chain" } },
    },
}
