# mDST_FW

面向《饥荒联机版》（DST）模组作者的 Lua 框架。用表或链式方法声明角色、物品、制作配方和游戏回调，统一检查配置，再交给游戏注册。运行时只依赖 DST 提供的 Lua 5.1 环境和游戏接口。

**第一次使用**可从[彩石工坊](examples/workshop/modmain.lua)开始。它把两块燧石加工成可拾取、堆叠的青色路标石，演示了物品、配方、模组选项和客户端分工。示例引用游戏已安装的资源，不附带游戏素材。

## 运行示例

在仓库根目录运行 `make example`，将生成的整个 `dist/mdst_workshop/` 目录复制到游戏的 `mods/` 下。也可从 GitHub Actions 成功运行的附件下载 `mdst_workshop`，将内容解压到同名目录。确认 `mods/mdst_workshop/modinfo.lua` 直接存在。

在新测试世界启用「mDST | 彩石工坊」。在制作菜单找到「路标石」，检查默认产量为一枚。丢到地面应呈青色，背包图标沿用燧石。再将模组选项改成两枚，重开世界验证。联机测试请让主机和远程客户端都安装同一版本。

## 接入已有模组

将 [scripts/mdst.lua](scripts/mdst.lua) 和 [scripts/mdst/](scripts/mdst/) 放到模组的 `scripts/` 下。分发时保留 [LICENSE](LICENSE)。使用旧入口时另带 [scripts/core/](scripts/core/)。仓库根目录是库，示例的 `modinfo.lua` 和 `modmain.lua` 不需要覆盖你的文件。

以下代码可直接放在已有模组的 `modmain.lua`，给绳索新增一条制作配方。

```lua
local app = require("mdst").new(env)

app:add("recipes", {
    name = "garden_rope",
    ingredients = {
        { type = "cutgrass", amount = 2 },
        { type = "twigs", amount = 1 },
    },
    config = { product = "rope" },
    description = "把草和细枝拧成绳。",
    filters = { "REFINE" },
})

app:finish()
```

`app:add("recipes", config)` 等价于 `app:recipes():new(config):finish()`。构建器的 `:finish()` 返回应用，只有 `app:finish()` 会执行注册。建议每个模组创建一个应用，由各功能文件接收同一实例，最后统一提交。

新增角色或预制件时，推荐用 `app:prefab_file("garden_items")` 指定唯一文件名，并在 `scripts/prefabs/garden_items.lua` 返回 `require("mdst").export("garden_items")`。这样游戏能在自己的预制件加载阶段收集依赖。完整写法见[预制件指南](docs/prefabs.md)。

## 按任务查文档

| 目标 | 模块和参考 |
| --- | --- |
| 创建角色、基础皮肤、起始物品、战斗和幽灵效果 | [character](docs/character.md) |
| 定义实体、拾取物、装备和组件 | [prefabs](docs/prefabs.md) |
| 定义常规、角色、拆解配方和制作分类 | [recipes、filters](docs/recipes.md) |
| 注册资源、图标和多语言文本 | [resources、strings](docs/modules.md#资源与文案) |
| 修改现有实体、组件、界面和状态图 | [hooks](docs/modules.md#游戏回调) |
| 接收和发送客户端、服务端及分片消息 | [rpc](docs/modules.md#跨端消息) |
| 增加食材标签及烹饪配方 | [cooking](docs/modules.md#食材与料理) |
| 拆分文件、开发自定义模块、理解注册顺序 | [架构与扩展](docs/architecture.md) |
| 继续使用旧链、排查错误、游戏内验收 | [迁移与检查](docs/migration.md) |

## 本地验证

单元测试仅需要 Lua。在仓库根目录运行以下命令。

```sh
lua5.1 tests/run.lua
lua5.1 tests/run.lua character prefabs
```

完整检查还需要 Make、对应的 `luac` 和 Luacheck。在 Debian 或 Ubuntu 可安装 `make lua5.1 lua5.4 lua-check`。

```sh
make check
make check LUA=lua5.4 LUAC=luac5.4
```

[CI](.github/workflows/ci.yml) 在两个版本执行语法检查、静态分析、模拟接口测试和打包后的示例加载测试。5.4 仅用于额外兼容性检查。离线测试不能确认美术资源、游戏版本差异或真实的网络复制效果。

## 许可

框架和本仓库的示例代码采用 [MIT 许可](LICENSE)。游戏及第三方资源的权利归各自权利人所有。
