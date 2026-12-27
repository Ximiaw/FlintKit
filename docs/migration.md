# 升级与发布

[回到首页](../README.md) · [应用生命周期](architecture.md) · [方法速查](api.md)

## 资源校验和日志排查

`check`、`pack` 和 `release` 现在会校验分发目录内的贴图、图集和动画包。原先被直接复制的损坏资源可能阻止生成新包。按错误路径检查大小写、图集引用和压缩包结构。可选的 [`flint.assets.json`](tools.md#检查模组资源) 能补充检查动态生成的文件名和必需动作，无需修改运行时代码或存档。排查已安装模组可用 [`flint.py logs`](tools.md#对照客户端与专服日志)。

## 咔哒蒸汽社与单次动作

新增独立示例 [咔哒蒸汽社](../examples/automation/README.md)，原有示例无需迁移。动作可用 `invalid_hold_action = true` 或 `:set_invalid_hold_action(true)` 禁止按住重复操作，省略时保留引擎默认行为。对应接口见 DST 的 `actions.lua` 和 `components/playercontroller.lua`。

## 本次破坏性变更

完整替换模组中的 `scripts/mdst.lua` 和 `scripts/mdst/`，删除 `scripts/core/`。同时更新专服与客户端。使用多个示例时，优先安装 [`make release` 生成的独立包](tools.md)，避免混用不同版本的 Lua 模块。

应用入口统一为 `require("mdst").new(env, args)`。配置表和链式声明可以混用。注册预制件、角色或放置预览时，必须指定导出文件。下面展示两个文件如何配对。

`modmain.lua`

```lua
local app = require("mdst").new(env):prefab_file("garden_items")
app:add("prefabs", {
    prefab_name = "garden_pin", bank = "flint", build = "flint", animation = "idle",
    inventory_item = true, components = { "stackable" },
})
require("mdst.audit").check(app)
app:finish()
```

`scripts/prefabs/garden_items.lua`

```lua
return require("mdst").export("garden_items")
```

| 涉及的声明 | 当前写法 |
| --- | --- |
| 预制件外观与组件 | `bank` 和 `components` 对应 `set_bank(name)` 和 `set_components(list)`。后者替换整个数组，追加一项用 `add_component(name, init)` |
| 预制件初始化 | 两端共用逻辑放在 `common_postinit`，服务端组件就绪后执行 `master_postinit`。完全接管创建过程用 `factory` 或 `set_factory(fn)` |
| 物品图标 | 使用 `set_inventory_item(atlas, image)`。配置表中设置图标时需启用 `inventory_item` 或 `equippable` |
| 角色初始物品 | `start_items` 只接受物品 ID 数组。使用重复 ID 声明数量，图标由物品自行配置 |

可在预检前用 [字段检查器](tools.md#配置字段检查) 发现不再使用的顶层字段。其他模块仍按各自的字段表声明，例如动作的 `component` 和钩子的 `fn`。

## 存档与世界

- 档案馆试炼与遗迹回响只能由其中一个模组接管长蜈。未完成的战斗需要同时保存 `fk_archive` 和 `fk_trial`。缺少其中一项时，下一场从 200 节开始。已通关的解密台使用 `fk_archive_won` 标记。
- 开启长蜈会移除原版档案馆蜈蚣和空壳。停用地表规则前，先让所有玩家回到陆地，向祭坛献燧石，等冰裂结束后保存。直接停用可能留下冰面、时钟或降水状态。详见[遗迹回响](relics.md)。
- 自定义世界生成请使用新的测试世界。修改模组自己的存档结构时，使用[版本迁移](persistence.md)逐版转换数据，单独测试保存、读档和失败处理。

## 排查错误

例如 `mdst prepare recipes[3]` 指第 3 条声明在配方预检中失败。该编号按整个应用的声明顺序计算。先定位声明，再检查末尾的字段名和游戏 API 名。

| 现象 | 优先检查 |
| --- | --- |
| `missing DST API` | 是否传入正确的 `env`、是否在 `modmain.lua` 初始化、目标游戏版本是否提供该 API |
| `duplicate prefab` | 角色和皮肤名也占用预制件 ID，包含自动生成的 `_none` |
| `conflicting STRINGS path` | 同一文案是否同时由独立 strings 和领域模块设置，父路径是否被写成了文本 |
| `app:prefab_file(id) is required` | 在 `prepare` 或 `finish` 之前指定导出文件名 |
| `no pending prefab file` | 检查 `prefab_file`、文件名和 `export` 参数是否完全一致。检查是否手工重复添加了 PrefabFiles |
| `pending prefab file` | 另一个应用尚未导出同名文件，或上次加载中断。使用唯一前缀并重新启动测试环境 |
| `application is failed` | 查阅第一次错误。注册阶段可能已经部分修改引擎，避免继续使用失败实例 |
| 图标空白、物品不可见 | 逐一核对资产路径大小写、图集元素、动画 bank/build 和依赖 |
| 客户端索引空组件 | 检查组件操作是否在主模拟端，需同步的数据应走游戏副本和网络变量 |

## 发布前检查

1. 在仓库执行 `make check` 和 `make check LUA=lua5.4 LUAC=luac5.4`。查看打包目录，确认模组根目录只有需要的代码、资源和许可。
2. 在新测试世界检查创建界面、进入世界、配方显示和资源加载。确认主机与加入者使用相同设置和模组版本。
3. 用远程客户端重复拾取、堆叠、装备、卸下和制作，分别查看两端日志。在专用服务器复查涉及 UI、玩家身份和权限的回调。
4. 角色模组验证第一次生成、复活、变鬼、重连、保存和读档。确认物品不重复发放、速度效果不叠加。
5. 涉及分片时测试进出洞穴和分片重连。涉及自定义 RPC 时测试无效参数被拒绝。最后与预期同时安装的其他模组一起验证。

框架不会检查所有第三方模组 ID、图片内容、组件实现和真实游戏存档。离线测试通过仅代表模拟的接口契约成立。
