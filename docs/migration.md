# 从旧版 core 迁移

[回到首页](../README.md) · [应用生命周期](architecture.md)

## 入口与链式写法

保留 `scripts/core/` 时，原有的连续链仍可运行。

```lua
local app = require("core.application"):init(env):args({ speed = 1.1 })
app:character():new()
    :set_info("garden_ember", "FEMALE")
    :set_status(120, 160, 180)
    :set_monicker("余烬")
    :finish()
app:finish()
```

新入口写成 `local app = require("mdst").new(env, { speed = 1.1 })` 即可。上例角色仍需提供对应资源，见[角色指南](character.md)。

| 旧用法 | 迁移建议 |
| --- | --- |
| 先 `local app = require("core.application")`，单独调用 `app:init(env)` 并忽略返回值 | 保存 `init` 返回的新实例。每次初始化有独立队列和参数 |
| 直接调用 `core.character.init/start/load_game` 或访问 `data`、`STACK` | 这些内部接口已移除。两个旧模块路径现在返回适配器，声明请用应用入口 |
| 依赖配置表上挂载的方法、回调里再修改声明 | 构建器和配置分离。回调收到普通配置表，实例数据放在实体或组件上 |
| 每次 `finish` 后在同一个应用上追加 | 一次声明、统一提交。成功后的重复提交无操作，新增内容要在提交前完成 |
| 旧版 `set_fn` 同时初始化两端 | `set_fn` 只处理主模拟端。标签、外观与网络变量放入 `set_common_postinit` |
| 直接传 `{ fn = factory }` | 保留原生工厂语义，函数须返回实体、处理网络及组件，不能与自动构造步骤混用 |
| 使用空的角色初始化回调激活内置行为 | 属性和标签默认生效。空回调可删除 |
| 小地图只传 XML | `set_mini_map_icon(atlas, icon)` 第二个参数是实际图集元素，默认取角色 ID 加 `.png` |
| 手动在初始化中再次发起始物品 | 删除重复发放逻辑。框架写入新生清单，由游戏处理发放 |
| 范围伤害过滤函数没有返回值 | 明确返回布尔值，参数顺序为候选目标、攻击者、配置、应用参数 |
| 旧配置依赖 `false` 被忽略或 0 被替换 | 显式布尔值保留。零值是否合法取决于字段，例如伤害倍率允许 0，攻击间隔必须大于 0 |
| 料理省略了 `recipe.weight` | 现在注册时自动补 1，不修改原表。旧版可显式填 1，避免 DST 768999 的 `scripts/cooking.lua` 在 `CalculateRecipe` 中对空值执行运算 |

## 接入遗迹回响

现有应用无需改动。`mdst.chain`、`mdst.regimes`、`mdst.placers` 均为[可选模块](architecture.md#可选玩法模块)。框架本身不注册 Boss 或改动世界。要运行整套玩法，使用 `make relics` 的独立模组包，保留其 `scripts/components/` 和 `scripts/prefabs/` 入口。

旧存档开启 Boss 会移除已生成的档案馆蜈蚣和空壳。停用地表规则前，先让所有玩家回到陆地，向祭坛献燧石，等冰裂结束后保存。直接停用模组会跳过退出回调，可能留下冰面、时钟或降水状态。参见[安装与验证](relics.md)。

## 排查错误

例如 `mdst prepare recipes[3]` 指第 3 条声明在配方预检中失败。该编号按整个应用的声明顺序计算。先定位声明，再检查末尾的字段名和游戏 API 名。

| 现象 | 优先检查 |
| --- | --- |
| `missing DST API` | 是否传入正确的 `env`、是否在 `modmain.lua` 初始化、目标游戏版本是否提供该 API |
| `duplicate prefab` | 角色和皮肤名也占用预制件 ID，包含自动生成的 `_none` |
| `conflicting STRINGS path` | 同一文案是否同时由独立 strings 和领域模块设置，父路径是否被写成了文本 |
| `no pending prefab file` | 检查 `prefab_file`、文件名和 `export` 参数是否完全一致。检查是否手工重复添加了 PrefabFiles |
| `pending prefab file` | 另一个应用尚未导出同名文件，或上次加载中断。使用唯一前缀并重新启动测试环境 |
| `application is failed` | 查阅第一次错误。注册阶段可能已经部分修改引擎，避免继续使用失败实例 |
| 图标空白、物品不可见 | 逐一核对资产路径大小写、图集元素、动画 bank/build 和依赖，优先使用 PrefabFiles |
| 客户端索引空组件 | 检查组件操作是否在主模拟端，需同步的数据应走游戏副本和网络变量 |

## 发布前检查

1. 在仓库执行 `make check` 和 `make check LUA=lua5.4 LUAC=luac5.4`。查看打包目录，确认模组根目录只有需要的代码、资源和许可。
2. 在新测试世界检查创建界面、进入世界、配方显示和资源加载。确认主机与加入者使用相同设置和模组版本。
3. 用远程客户端重复拾取、堆叠、装备、卸下和制作，分别查看两端日志。在专用服务器复查涉及 UI、玩家身份和权限的回调。
4. 角色模组验证第一次生成、复活、变鬼、重连、保存和读档。确认物品不重复发放、速度效果不叠加。
5. 涉及分片时测试进出洞穴和分片重连。涉及自定义 RPC 时测试无效参数被拒绝。最后与预期同时安装的其他模组一起验证。

框架不会检查所有第三方模组 ID、图片内容、组件实现和真实游戏存档。离线测试通过仅代表模拟的接口契约成立。
