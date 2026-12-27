name = "FlintKit | 咔哒蒸汽社"
description = "从一口锅炉开办七台怪机器。左键打开锅炉仓，右键切换燃料与工序，靠风力也能开工。"
author = "FlintKit contributors"
version = "1.0.0"
api_version = 10
dst_compatible = true
all_clients_require_mod = true
client_only_mod = false
icon_atlas = "modicon.xml"
icon = "modicon.tex"
configuration_options = {
    {
        name = "api_style", label = "示例 API 写法", default = "table",
        options = { { description = "配置表", data = "table" }, { description = "链式", data = "chain" } },
    },
}
