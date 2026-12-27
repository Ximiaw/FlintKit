# FlintKit · 燧石工具箱

[![Lua CI](https://github.com/Ximiaw/FlintKit/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Ximiaw/FlintKit/actions/workflows/ci.yml)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72)](#本地验证)
[![MIT](https://img.shields.io/badge/License-MIT-397A59)](LICENSE)

**FlintKit 是一个给《饥荒联机版》（DST）模组作者用的 Lua 框架。** 34 个声明模块覆盖角色、物品、制作、战斗、世界生成、界面和联机交互。可以使用配置表或链式 API。框架会先检查配置和重名，再按模块优先级注册，并将实体的公共初始化与主模拟端逻辑分开。

[新建模组](docs/tools.md) · [接入已有模组](#接入已有模组) · [两种写法](docs/api.md) · [烽火驿站](docs/beacon.md) · [星火远征](docs/expedition.md) · [共鸣训练场](docs/training.md) · [彩石工坊](#运行彩石工坊) · [档案馆试炼](#挑战棱镜长蜈) · [遗迹回响](#试玩遗迹回响) · [模块指南](#模块指南) · [架构与扩展](docs/architecture.md)

## 新建一个可安装的模组

在仓库根目录运行以下命令。需要 Python 3.9+ 和 `luac5.1`。

```sh
python3 tools/flint.py new projects/pine_camp
python3 tools/flint.py check projects/pine_camp
python3 tools/flint.py pack projects/pine_camp
```

将 `dist/release/pine_camp.zip` 解压到游戏的 `mods/`。新项目带一条可制作的绳索配方和两种 API 入口。打包工具为每个项目生成独立的框架模块名，降低多个模组同时加载不同版本时的冲突。见[目录约定与分发指南](docs/tools.md)。

使用 LuaLS 的作者可以运行 `make hints KIT=pine_camp_kit` 生成[编辑器补全](docs/tools.md#编辑器补全)。手工接入的项目用 `make hints`。新项目还会在注册前[检查配置表的字段拼写](docs/tools.md#配置字段检查)。

**只想试玩示例**可以执行 `make release`，从 `dist/release/` 选取需要的 ZIP。档案馆试炼和遗迹回响包含同一个 Boss，同时启用时请在遗迹回响关闭 Boss。

## 接入已有模组

从当前版本的仓库中取出 [mdst.lua](scripts/mdst.lua) 和整个 [mdst/](scripts/mdst/) 目录，放进模组的 `scripts/`。保留自己的 `modinfo.lua` 和 `modmain.lua`，无需安装额外的 Lua 库。

```text
my_mod/
├── modinfo.lua
├── modmain.lua
└── scripts/
    ├── mdst.lua
    └── mdst/
```

> 仓库原名 `mDST_FW`。改名后 Lua 入口仍是 `require("mdst")`。使用旧版 `core.application` 的项目还需复制 [scripts/core/](scripts/core/)，详见[迁移指南](docs/migration.md)。

### 第一条配方

在 `modmain.lua` 中加入下面的代码，让玩家用两份草和一根树枝制作绳索。它使用游戏已有的材料、产物和图标，无需准备美术资源。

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

这里有两次 `finish()`。第一次结束配方的链式配置，返回应用。最后的 `app:finish()` 才会检查并注册全部声明。多个功能文件可以[共用同一个应用](docs/architecture.md#从声明到生成)，在入口统一提交。

### 用配置表写同一条配方

下面这段可以直接替换上面的链式示例。两段只选一段，避免重复注册 `garden_rope`。

```lua
local app = require("mdst").new(env)
app:add("recipes", {
    name = "garden_rope",
    ingredients = { { type = "cutgrass", amount = 2 }, { type = "twigs", amount = 1 } },
    config = { product = "rope" },
    description = "把草和细枝拧成绳。",
    filters = { "REFINE" },
})
app:finish()
```

**六个示例都可以切换写法。** 在模组配置中把「示例 API 写法」从「配置表」改为「链式」，重新加载世界即可。两种入口共享回调、资源和存档。先看[彩石工坊](examples/workshop/modmain.lua)的完整对照，再看[训练场技能](examples/training/scripts/fk_training/player.lua)和[远征职业](examples/expedition/scripts/fk_expedition/growth.lua)。

[两种 API 对照与模块方法表](docs/api.md) · [注册顺序与扩展](docs/architecture.md) · [角色配方与拆解](docs/recipes.md)

## 烽火驿站 · 从右键操作到背包交易

运行 `make beacon`，把 `dist/fk_beacon/` 装到专服和客户端。用两根树枝建一座驿站，右键「问询」，再用一根树枝换一块燧石。驿站会记录成交次数，旅伴菜单可以组队。若与远征、训练场一同启用，左上角的书本、双剑、锤子入口会共用一排，面板互斥展开。

| 想做什么 | 模块与示例 |
| --- | --- |
| 添加右键操作、预测动画、状态时间线和特效 | [Action、StateGraph、Effects](docs/interaction.md) · [问询](examples/beacon/scripts/fk_beacon/interaction.lua) |
| 挂载组件和副本，校验背包容量，清理事件，叠加属性 | [Component、Inventory、Event、Attribute](docs/runtime.md) · [交换物资](examples/beacon/scripts/fk_beacon/runtime.lua) |
| 写分支对话、组队、邀请和离场接任 | [Dialogue、Party](docs/social.md) · [驿站菜单](examples/beacon/scripts/fk_beacon/social.lua) |
| 做可翻页的动态列表、悬停提示、确认和事件刷新 | [UI](docs/ui.md) · [驿站面板](examples/beacon/scripts/fk_beacon/panel.lua) |
| 校验请求类型、限频、检查声明与注册失败 | [服务端 RPC](docs/modules.md#服务端-rpc-入参约束) · [诊断](docs/architecture.md#定位声明问题) |

[安装与验收记录](docs/beacon.md) · [安装九个可选模块](docs/architecture.md#交互实体和社交) · [查看全部方法](docs/api.md#方法速查)

## 星火远征 · 八个冒险模块

运行 `make expedition`，将 `dist/fk_expedition/` 装到专服和客户端，在**新建的默认地表测试世界**启用「FlintKit | 星火远征」。点击左上角书本打开远征手册，在营地接取委托，在整备页用星砂强化套装，再到遗迹页前往星林，挑战两室守卫。使用自定义地皮的存档应保留模组。

| 模块 | 可以直接在示例里试什么 |
| --- | --- |
| [装备 Equipment](docs/equipment.md) | 穿脱晨星套装、触发词条与套装加成、强化和镶嵌 |
| [职业 Profession](docs/profession.md) | 修炼升级、按等级解锁技能和转职 |
| [任务 Quest](docs/quest.md) | 接委托、监听通关事件、领取一次奖励、重新接取 |
| [经济 Economy](docs/economy.md) | 买卖星砂、查看个人库存、定时补货 |
| [界面 UI](docs/ui.md) | 展开与收起面板、观察战力条、发起操作 |
| [地图 WorldGen](docs/worldgen.md) | 到新生成的星林查看独立地皮、房间和资源 |
| [行为 AI](docs/ai.md) | 观察守卫选敌和防御状态，比较两种状态下的伤害 |
| [副本 Dungeon](docs/dungeon.md) | 限时推进两个房间、退出、读档续战、结算 |

[试玩步骤和验收数字](docs/expedition.md) · [模块安装与执行顺序](docs/architecture.md#冒险模块与地图生成) · [示例源码](examples/expedition/) · [专服自检](tests/dst/expedition.lua)

## 从共鸣训练场看六个基础模块

运行 `make training`，把 `dist/fk_training/` 复制到游戏 `mods/` 下，在独立测试世界启用「FlintKit | 共鸣训练场」。点击左上角双剑图标，再点「召唤 / 共鸣」召唤晶柱，再点击释放技能。面板会同步显示护盾、阶段、蓄力与胜场。详见[安装、玩法和单客户端专服验收](docs/training.md)。

在自己的应用中，先用 `local kit = require("mdst.foundations")(app)` 安装六个模块。也可以只安装需要的几个，见[架构与扩展](docs/architecture.md#基础玩法模块)。

| 想做什么 | 模块 |
| --- | --- |
| 实现可叠层、可驱散、按时触发和到期的效果 | [Buff](docs/buff.md) |
| 定义主动技能、被动事件、条件、消耗与冷却 | [Skill](docs/skill.md) |
| 计算暴击、穿透、元素抗性、护盾和实际伤害 | [Combat](docs/combat.md) |
| 管理阶段、仇恨、技能轮换、狂暴和胜利 | [Boss](docs/boss.md) |
| 保存实体与玩家进度、检查和迁移旧数据 | [Persistence](docs/persistence.md) |
| 声明网络变量，验证服务端写入并监听客户端变化 | [Network](docs/network.md) |

## 运行彩石工坊

[彩石工坊](examples/workshop/modmain.lua) 是一个完整的示例模组。用两块燧石制作一枚路标石，丢到地面时呈青色，收进背包后可以堆叠。模组选项还能把每次的产量改为两枚。

1. 在仓库根目录运行 `make example`，或从 [GitHub Actions](https://github.com/Ximiaw/FlintKit/actions/workflows/ci.yml?query=branch%3Amain) 最近一次成功运行中下载 `mdst_workshop` 附件。
2. 将 `dist/mdst_workshop/` 复制到游戏的 `mods/` 下。若使用附件，解压到 `mods/mdst_workshop/`，确保该目录下能直接看到 `modinfo.lua`。
3. 在新测试世界启用「FlintKit | 彩石工坊」，搜索「路标石」并试做一枚。联机时，主机和客户端都要安装同一版本。

想知道物品如何进入游戏？对照看 [modmain.lua](examples/workshop/modmain.lua) 里的 `app:prefab_file(...)` 和[预制件文件](examples/workshop/scripts/prefabs/mdst_workshop_items.lua)里的 `export(...)`。前者收集定义，后者在游戏加载预制件时交给引擎。

## 挑战棱镜长蜈

运行 `make archive`，把 `dist/fk_archive_trial/` 放入服务器和客户端的 `mods/` 目录。在带洞穴的世界启用「棱镜长蜈 · 档案馆试炼」。独立版只包含档案馆挑战，不需要地表献祭或额外前置模组。**请先备份存档，启用后会替换原版档案馆蜈蚣和空壳。请勿与遗迹回响中的长蜈同时启用。**

到解密台旁找一组「红、红、蓝、红」，击碎中间那颗蓝宝石就能消掉三颗红宝石。连消可以推迟预警、提高奖励，错过机会会激怒长蜈。全员离场 30 秒后从本阶段起点重来。击败全部 200 节可获得棱镜之心，最高档还能拿到彩虹宝石。

[玩家手册](examples/archive/README.md) · [计分与战斗实现](docs/relic-boss.md) · [独立模组入口](examples/archive/modmain.lua)

## 试玩遗迹回响

[遗迹回响](docs/relics.md) 是一个独立的玩法模组。到洞穴档案馆击碎长蜈的宝石体节，让同色宝石接成三连。回到地表，建造回响祭坛，用七种宝石切换天气、昼夜、月相和植被规则，用燧石解除。

运行 `make relics`，把 `dist/fk_relics/` 复制到游戏的 `mods/` 下。**建议新建带洞穴的测试世界**，启用「FlintKit | 遗迹回响」。Boss 会取代原版档案馆蜈蚣，火山和冰裂可能破坏基地。两项功能可分别关闭。

[安装与祭品表](docs/relics.md) · [Boss 机制](docs/relic-boss.md) · [三种天气](docs/relic-weather.md) · [四种生态规则](docs/relic-ecology.md) · [模组入口](examples/relics/modmain.lua)

## 模块指南

| 想做什么 | 从哪里开始 |
| --- | --- |
| 创建角色，设置皮肤、初始物品、战斗和幽灵效果 | [角色与基础皮肤](docs/character.md) |
| 制作可拾取、可装备的物品，配置组件和两端回调 | [预制件与物品](docs/prefabs.md) |
| 添加制作分类、普通配方、角色专属配方和拆解规则 | [配方与筛选器](docs/recipes.md) |
| 注册图集、地图图标和多语言文本 | [资源与文案](docs/modules.md#资源与文案) |
| 修改已有实体、组件、界面和状态图 | [游戏回调](docs/modules.md#游戏回调) |
| 在客户端、服务端与世界分片之间传递消息 | [跨端消息](docs/modules.md#跨端消息) |
| 定义食材标签和烹饪锅配方 | [食材与料理](docs/modules.md#食材与料理) |
| 实现分节战斗、可存档的互斥世界规则或建筑预览 | [可选玩法模块](docs/architecture.md#可选玩法模块) |
| 编写自己的模块，指定注册优先级 | [实现自定义模块](docs/architecture.md#实现自定义模块) |

## 本地验证

只运行测试需要 Lua 5.1。完整检查还需 Make、Python 3.9+、对应版本的 `luac` 和 Luacheck。

```sh
lua5.1 tests/run.lua                    # 全部离线测试
lua5.1 tests/run.lua character prefabs  # 只测角色与预制件
lua5.1 tests/run.lua expedition         # 运行远征联动测试
lua5.1 tests/run.lua builders dual     # 构建器边界与六个示例的两种声明对照
make test-tools                        # 脚手架、独立 ZIP 和双写法加载
make check                             # 语法、静态分析、测试和六个示例双模式验收
make check LUA=lua5.4 LUAC=luac5.4      # 额外兼容性检查
```

[CI](.github/workflows/ci.yml) 会执行上面的入门配方，并在模拟环境中加载打包后的示例。美术资源、存档和真实联机同步仍需按[发布前检查清单](docs/migration.md#发布前检查)进游戏验证。

## 许可

框架与示例代码采用 [MIT 许可](LICENSE)。分发时请保留版权和许可声明。游戏及第三方资源的权利归各自权利人所有。
