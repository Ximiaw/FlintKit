# FlintKit · 燧石工具箱

[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72)](#本地验证)
[![CI](https://img.shields.io/badge/CI-Lua_5.1_%2B_5.4-40566B)](https://github.com/Ximiaw/FlintKit/actions/workflows/ci.yml)
[![MIT](https://img.shields.io/badge/License-MIT-397A59)](LICENSE)

FlintKit 是面向《饥荒联机版》（DST）模组作者的 Lua 框架。你可以用**配置表或链式调用**定义物品、角色、技能和世界规则，按需组合 34 个模块。框架先检查配置和重名，再按顺序注册，并把主客端共有的初始化与服务端逻辑分开。

[新建模组](#新建模组) · [接入已有模组](#接入已有模组) · [试玩示例](#试玩示例) · [模块指南](#模块指南) · [API 速查](docs/api.md#方法速查) · [架构与扩展](docs/architecture.md) · [AI 辅助开发](#ai-辅助开发)

## 新建模组

准备 Python 3.9+ 和 `luac5.1`，在仓库根目录运行以下命令。

```sh
python3 tools/flint.py new projects/pine_camp
python3 tools/flint.py check projects/pine_camp
python3 tools/flint.py pack projects/pine_camp
```

将 `dist/release/pine_camp.zip` 解压到游戏的 `mods/`，确认存在 `mods/pine_camp/modinfo.lua`。启用模组后，用两根树枝和一份草试做绳索。要改配方，编辑 `projects/pine_camp/scripts/pine_camp/recipes.lua`，再执行检查和打包命令。

脚手架在打包时为每个项目生成独立的框架入口。这个项目使用 `require("pine_camp_kit")`，文档里的 `require("mdst.gameplay")` 对应 `require("pine_camp_kit.gameplay")`。运行 `make hints KIT=pine_camp_kit` 可生成 LuaLS 补全文件。

[项目布局与打包](docs/tools.md) · [配置字段检查](docs/tools.md#配置字段检查) · [编辑器补全](docs/tools.md#编辑器补全)

## 接入已有模组

将 [mdst.lua](scripts/mdst.lua) 和整个 [mdst/](scripts/mdst/) 复制到模组的 `scripts/` 下，保留现有的 `modinfo.lua` 和 `modmain.lua`。游戏运行时无需额外的 Lua 库。声明预制件、角色或放置预览时，还需[配置预制件文件](docs/architecture.md#预制件注册)。

下面在 `modmain.lua` 中增加一条精炼配方，用两份草和一根树枝制作绳索。**两种写法选一种**，避免重复注册 `garden_rope`。

### 配置表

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

<details>
<summary><strong>展开查看同一条配方的链式写法</strong></summary>

```lua
local app = require("mdst").new(env)

app:recipes():new()
    :set_name("garden_rope")
    :add_ingredient("cutgrass", 2)
    :add_ingredient("twigs", 1)
    :set_config({ product = "rope" })
    :set_description("把草和细枝拧成绳。")
    :set_filters({ "REFINE" })
    :finish()

app:finish()
```

链末的 `:finish()` 返回应用。最后的 `app:finish()` 才会统一检查并注册全部声明。

</details>

如果模组已有应用，直接把配方声明放在它的 `app:finish()` 之前。多个文件可以[共用一个应用](docs/architecture.md#从声明到生成)，也可以[批量添加声明](docs/api.md#批量声明与复用)。

## 试玩示例

每个示例都能独立安装。初次接触框架可以从**彩石工坊**开始，想看一次右键操作如何触发服务端交易，可以先玩**烽火驿站**。

1. 从 [GitHub Actions](https://github.com/Ximiaw/FlintKit/actions/workflows/ci.yml) 选择目标分支的成功构建，下载并解开 `FlintKit-Demos` 附件。也可以在仓库根目录执行 `make release`，从 `dist/release/` 取包。
2. 将选中的模组 ZIP 解压到 `mods/`。例如彩石工坊应有 `mods/mdst_workshop/modinfo.lua`。联机时服务器和客户端安装同一版本。
3. 在独立测试存档中启用模组。八个示例默认使用配置表，可在模组配置中切换为链式写法，重载世界后生效。[对照两种写法的源码](docs/api.md#在八个示例中切换)

| 示例与指南 | 进游戏后先试什么 | 独立安装包 | 源码 |
| --- | --- | --- | --- |
| 彩石工坊 | 用两块燧石制作路标石，观察地面外观和背包堆叠 | `mdst_workshop.zip` | [配方与物品](examples/workshop/modmain.lua) |
| [蛾灯守夜人](examples/vigil/README.md) | 种夜灯花、建塔添粉，独自或组队挑战吞昼蛾后 | `fk_vigil.zip` | [守夜战斗](examples/vigil/scripts/fk_vigil/battle.lua) |
| [共鸣训练场](docs/training.md) | 点左上角双剑，召唤晶柱，再次共鸣破盾、蓄力 | `fk_training.zip` | [玩家技能](examples/training/scripts/fk_training/player.lua) |
| [咔哒蒸汽社](examples/automation/README.md) | 建锅炉仓、收割机和压料机，把草自动做成绳 | `fk_automation.zip` | [工序与调度](examples/automation/scripts/fk_automation/production.lua) |
| [烽火驿站](docs/beacon.md) | 用两根树枝建驿站，右键「问询」换燧石或组队 | `fk_beacon.zip` | [对话与组队](examples/beacon/scripts/fk_beacon/social.lua) |
| [星火远征](docs/expedition.md) | 在新地表世界点左上角书本，接委托、强化装备、挑战遗迹 | `fk_expedition.zip` | [远征手册](examples/expedition/scripts/fk_expedition/panel.lua) |
| [档案馆试炼](examples/archive/README.md) | 到洞穴解密台击碎宝石体节，让同色三连消除 | `fk_archive_trial.zip` | [独立入口](examples/archive/modmain.lua) |
| [遗迹回响](docs/relics.md) | 在地表祭坛献宝石切换世界规则，用燧石解除 | `fk_relics.zip` | [祭坛与献祭](examples/relics/scripts/fk_relics/altar.lua) |

> [!WARNING]
> **请先备份存档。** 档案馆试炼和遗迹回响都会替换原版档案馆蜈蚣与空壳。若同时安装，请在遗迹回响中关闭 Boss。火山和冰裂可能破坏基地。星火远征会生成自定义地皮，已有这类地皮的存档应保留模组。

## 模块指南

内置模块可以直接声明。可选模块先安装到当前应用，例如 `require("mdst.foundations")(app, { "buff", "skill" })` 只启用增益和技能。下表使用手工接入时的模块路径。

| 入口 | 模块文档 |
| --- | --- |
| 内置内容 | [角色与皮肤](docs/character.md) · [物品与预制件](docs/prefabs.md) · [配方与制作分类](docs/recipes.md) · [食材与料理](docs/modules.md#食材与料理) |
| 内置接口 | [资源与文案](docs/modules.md#资源与文案) · [游戏回调](docs/modules.md#游戏回调) · [跨端 RPC](docs/modules.md#跨端消息) |
| [`mdst.foundations`](docs/architecture.md#基础玩法模块) | [存档](docs/persistence.md) · [网络变量](docs/network.md) · [战斗](docs/combat.md) · [增益](docs/buff.md) · [技能](docs/skill.md) · [Boss](docs/boss.md) |
| [`mdst.adventure`](docs/architecture.md#冒险模块与地图生成) | [装备](docs/equipment.md) · [职业](docs/profession.md) · [任务](docs/quest.md) · [经济](docs/economy.md) · [AI](docs/ai.md) · [副本](docs/dungeon.md) · [界面](docs/ui.md) |
| [`mdst.gameplay`](docs/architecture.md#交互实体和社交) | [动作、状态图与特效](docs/interaction.md) · [组件、背包、事件与属性](docs/runtime.md) · [对话与组队](docs/social.md) |
| 单独注册 | [世界生成](docs/worldgen.md) · [世界规则与建筑预览](docs/architecture.md#可选玩法模块) |

世界生成使用独立的 `modworldgenmain.lua`。需要扩展框架时，参照 [`app:use` 示例](docs/architecture.md#实现自定义模块)。遇到注册错误时，可用 [`mdst.inspect`](docs/architecture.md#定位声明问题) 查看声明顺序和失败位置。

### 多人玩法的异常恢复

[蛾灯守夜人](examples/vigil/README.md)演示了如何把副本、交易和玩家进度接到一起。

- 在[副本回调](docs/dungeon.md#场次失败通知和清场错误)中用场次标识核对参战资格，异常结束时解除队伍和建筑占用。
- 用[奖励账本](docs/runtime.md#分批发奖与补领)按玩家记录发放进度，让玩家在背包腾出空间或重连后补领剩余物品。
- 多个控制器共用存档时，用[组合读档](docs/persistence.md#组合读档)先验证全部记录，再更新运行状态和通知界面。

[异常复现与验收](docs/framework-gaps.md) · [升级注意事项](docs/migration.md#异常恢复和检查工具)

## AI 辅助开发

在 Codex 中打开完整的 FlintKit 仓库，可使用两项项目级 Skill。它们只针对 FlintKit，开发和排错都可以在本地完成，无需额外的 MCP 服务。

| Skill | 可以这样提问 |
| --- | --- |
| [`$flintkit-mod`](.agents/skills/flintkit-mod/SKILL.md) | `$flintkit-mod 给 pine_camp 增加一条精炼配方，保留两种 API 写法并打包。` |
| [`$flintkit-debug`](.agents/skills/flintkit-debug/SKILL.md) | `$flintkit-debug 排查压料机换档后，晚加入的玩家仍看到旧档位的问题。` |

其他助手可以直接读取表中的 `SKILL.md`。在仓库根目录运行 `lua5.1 tools/api.lua action` 查询安装方式、字段和对应测试。只知道方法名时，用 `lua5.1 tools/api.lua --find add_ingredient` 反查。[本地 API 查询](docs/tools.md#本地-api-查询) · [检查资源清单](docs/tools.md#检查模组资源) · [对照联机日志](docs/tools.md#对照客户端与专服日志)

### 参考与推荐

推荐 Zechariah0121 的 [dst-mod-engineering](https://github.com/Zechariah0121/dst-mod-engineering)。它的 Agent Skill 和 MCP 检索适合查找原版机制、研究联机问题和定位相关源码。我们参考了它按开发任务组织资料的思路。涉及 FlintKit 的注册入口、字段和测试，可直接使用上面的专用 Skill。

该知识库现行版本采用[自定义非商业许可](https://github.com/Zechariah0121/dst-mod-engineering/blob/main/LICENSE)，向 AI 提供其材料也受许可约束。收费接单等商业使用需事先取得书面授权。FlintKit 的两项 Skill 根据本仓库代码和文档独立编写，未打包对方的材料。

## 本地验证

离线测试只需 Lua 5.1。完整检查还需 Make、Python 3.9+、对应版本的 `luac` 和 Luacheck。

```sh
lua5.1 tests/run.lua                 # 全部离线测试
lua5.1 tests/run.lua docs dual       # 文档示例与两种 API 的一致性
make check                           # 静态分析、测试、脚手架与八个示例的双写法验收
make check LUA=lua5.4 LUAC=luac5.4    # Lua 5.4 兼容性
```

[框架双客户端验收](docs/acceptance.md)列出 34 个模块的代表路径与未覆盖范围。[咔哒蒸汽社专项验收](docs/automation-acceptance.md)记录了双人仓库同步、加工存档和地表与洞穴之间的实际往返。

[CI](.github/workflows/ci.yml) 会执行上面的两段配方，并在模拟环境中加载成品包。发布前请在游戏中核对资源、存档和联机同步，参照[发布前检查清单](docs/migration.md#发布前检查)。

## 许可

框架、示例代码和本仓库自编的 Skill 采用 [MIT 许可](LICENSE)。分发时请保留版权和许可声明。游戏及第三方资源的权利归各自权利人所有。
