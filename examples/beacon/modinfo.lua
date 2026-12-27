name = "FlintKit | 烽火驿站"
description = "用两根树枝造驿站，右键问询，交换燧石或邀请附近的玩家组队。"
author = "FlintKit contributors"
version = "0.1.0"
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
