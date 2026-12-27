# 架构与扩展

[回到首页](../README.md) · [内置模块](modules.md) · [迁移说明](migration.md)

## 从声明到生成

```text
modmain.lua
  ├─ mdst.new(env, args)             建立应用与独立上下文
  ├─ app:add / add_many / builder:new    记录配置和声明序号
  └─ app:finish()
       ├─ prepare                    排序、检查、生成注册函数
       └─ register                   写文案、安装回调、创建预制件定义
            └─ 有预制件时追加文件名到 PrefabFiles
                  └─ 游戏加载文件 → mdst.export → 引擎注册
                                      └─ 每次生成实体时执行构造函数
```

[应用](../scripts/mdst.lua)管理声明顺序和生命周期。[上下文](../scripts/mdst/context.lua)负责访问游戏、检查 ID 和处理共享资源。每个内置模块只处理一个领域。模块按需加载，单纯调用 `require("mdst")` 不会注册游戏内容。

模组自己持有应用。无需跨文件共享全局变量，也不要在各文件分别调用 `finish`。

```lua
-- modmain.lua
local app = require("mdst").new(env, { locale = "zh" }):prefab_file("garden_items")
require("garden.items")(app)
require("garden.recipes")(app)
app:finish()
```

```lua
-- scripts/garden/recipes.lua
return function(app)
    app:recipes():new()
        :set_name("garden_twine")
        :add_ingredient("cutgrass", 2)
        :set_config({ product = "rope" })
        :finish()
end
```

上例还需要返回声明函数的 `scripts/garden/items.lua` 和[预制件导出文件](migration.md#本次破坏性变更) `scripts/prefabs/garden_items.lua`。用模组专属目录和 ID 前缀，避免多个模组的 Lua 模块缓存和游戏注册名碰撞。若要混用不兼容版本，请在打包时一并更名入口、目录和内部 `require` 路径。

## 应用 API

| 调用 | 结果 |
| --- | --- |
| `mdst.new(env, args)` | 新应用。传入 `modmain.lua` 的 `env`，可选参数表默认 `{}` |
| `app:args(t)` | 替换参数表。无参数时重置为空表。已声明的回调也使用最终参数 |
| `app:module(name)` | 取得该模块的构建器。内置模块和已安装的扩展通常可以直接使用 `app:character()`、`app:skill()` 等同名方法 |
| `builder:new(config)` | 追加一条声明，返回可修改的新构建器。可连续调用多次 |
| `builder:finish()` | 返回所属应用。声明在 `new` 时已经入队 |
| `app:add(name, config)` | 表形式声明，返回应用 |
| `app:add_many(name, configs)` | 按密集数组顺序批量追加同一模块的声明。数组及元素类型全部检查后才入队，业务校验仍由 prepare 执行 |
| `app:use(name, adapter, priority)` | 安装一个扩展。仅对这个应用生效，优先级默认 100 |
| `app:prefab_file(id)` | 选择本应用的延迟加载文件，参数不含目录和扩展名 |
| `app:prepare()` | 可选。只进行预检，成功后冻结声明。仅在 open 状态可调用 |
| `app:finish()` | 自动预检并执行注册。成功后再次调用直接返回原应用 |
| `app:send(to, namespace, name, ...)` | 应用完成注册后发送 [RPC](modules.md#跨端消息) |

配置顶层会浅拷贝，嵌套对象可能包含带元表的游戏对象或回调，仍由调用者和框架共享。传入后请将嵌套表和参数视为只读。单个实体的可变数据应放在实例或组件上。框架不深拷贝或冻结引擎对象。

[两种 API 对照](api.md)列出各适配器的字段与集合追加方法。扩展的同名快捷入口只在安装它的应用生效。如果模块名与已有方法或字段冲突，保留原应用成员，仍可调用 `app:module(name)`。`file`、`current`、`publish` 是保留的生命周期字段。

### 执行顺序

按下表从小到大执行。优先级相同时保留源声明顺序。错误中的索引始终是应用中从 1 开始的原始声明序号。

| 优先级 | 模块 | 注册内容 |
| --- | --- | --- |
| 10、20 | resources、strings | 资源与独立文案 |
| 30、35 | hooks、rpc | 游戏回调和网络消息 |
| 40、50 | prefabs、character | 预制件、角色及基础皮肤 |
| 60、70 | filters、recipes | 制作筛选器和配方 |
| 80 | cooking | 食材、料理 |

状态通过 `app.state` 观察。正常路径为 `open → prepare → ready → register → finished`。预检会解析 API、调用部分模块加载器和构造器（如 Ingredient），内置模块都通过检查后才开始注册。预检或注册抛错会进入 `failed`，阻止重入和重放。部分引擎 API 可能立即执行用户回调，已经写入游戏的内容无法通用回滚。修正配置后在干净的游戏环境重新初始化。

### 预制件注册

使用 `prefabs`、`character` 或 `placers` 时，在预检前调用 `app:prefab_file(id)`，并提供[同名导出文件](../examples/workshop/scripts/prefabs/mdst_workshop_items.lua)。框架先收集定义，成功后把文件名追加到 `env.PrefabFiles`，原有列表会保留。游戏随后加载同名文件，文件必须用 `return` 原样返回 `mdst.export(id)` 的多个返回值。不要额外套表或括号。与应用不同，待导出队列会跨文件共享，以唯一文件名索引，每个批次只消费一次。相同名称的待处理批次会报错。没有预制件时不会添加文件。

未指定文件名时，包含上述声明的应用会在预检阶段报错。引擎负责加载依赖、查找资源和卸载预制件。可对照公开镜像的 [ModWrangler:RegisterPrefabs](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/scripts/mods.lua#L599-L640) 与 [LoadPrefabFile](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/scripts/mainfunctions.lua#L133-L167)。

## 实现自定义模块

例如给已有的组件注册客户端副本。下例只声明组件可复制，模组仍需实现 `scripts/components/garden_meter.lua` 和相应的副本文件。

```lua
local mdst = require("mdst")
local check = require("mdst.check")
local app = mdst.new(env)

local replica = { methods = {} }

function replica.methods:set_name(name)
    self.config.name = name
    return self
end

function replica.prepare(ctx, config)
    local name = check.id(config.name, "replica.name")
    ctx:claim("replica", name)
    local add = ctx:api("AddReplicableComponent")
    return function()
        add(name)
    end
end

app:use("replica", replica, 25)
app:module("replica"):new():set_name("garden_meter"):finish()
app:finish()
```

`methods` 可省略，此时调用者可用 `app:add("replica", { name = "garden_meter" })`。避免占用 `new`、`finish`、`app`、`name`、`entry`、`index`、`config` 和 `register`。扩展的 `prepare` 必须返回无参函数。把会改变游戏状态的操作放入这个函数。只需要组织多个已有声明时，使用普通 Lua 函数接收应用即可。

### 为扩展声明嵌套字段

[字段检查器](tools.md#配置字段检查)从适配器读取规则。若顶层字段与构建器的 `set_` 方法不一致，可以用 `config_fields` 列出顶层字段。若某个数组或映射的每一项只允许固定的字段，可用 `nested_fields` 指明。下面以对话节点为例。

```lua
return {
    config_fields = "id nodes metadata",
    nested_fields = {
        nodes = {
            config_fields = "text options",
            nested_fields = { options = "label next when run" },
        },
    },
}
```

把这两项配置放到适配器上，再通过 `app:use` 安装。检查器会逐项检查 `nodes` 中的节点和每个节点的选项。节点名由作者自定，`metadata` 内的业务键不受限制。叶子规则可以用空格分隔的字段名简写，等同于只含 `config_fields` 的表。规则按集合层级展开，不支持循环引用。

### 上下文与检查器

| 接口 | 用途 |
| --- | --- |
| `ctx.env`、`ctx.global`、`ctx.args` | 模组环境、游戏全局表和最终参数 |
| `ctx:get(key)` | 先读 env，再读 GLOBAL，均用 rawget 以避开严格全局变量检查。找不到时返回 nil |
| `ctx:need(key)`、`ctx:api(key)` | 前者要求值存在，后者额外要求函数或可调用对象 |
| `ctx:module(path)` | 优先用环境的 require 加载模块 |
| `ctx:claim(kind, id)` | 在当前应用内检查同类重名。角色、基础皮肤、预制件共用 prefab 类别 |
| `ctx:text(path, text)` | 预检 STRINGS 路径并返回写入函数。路径为非空字符串数组 |
| `ctx:registrar()` | 返回当前应用的预制件收集函数。未设置 `prefab_file` 时抛错 |
| `ctx:assets(list)`、`ctx:minimap(path)` | 在注册阶段追加资源、注册小地图图集。用到小地图时先预检 AddMinimapAtlas |

[mdst.check](../scripts/mdst/check.lua) 提供 `id(value, label)`、`string(value, label)`、`number(value, label, min, max)`、`type(value, expected, label)` 和 `list(value, label)`。通过时返回原值，失败时抛出带字段名的错误。数值边界可选且包含端点。数组必须从 1 连续编号。ID 由小写 ASCII 字母、数字和下划线组成，首位不能为数字。

## 可选玩法模块

[遗迹回响入口](../examples/relics/modmain.lua) 展示了如何按配置加载模块。仅复制框架文件不会启用这些玩法。

| 模块 | 接入方式与数据边界 |
| --- | --- |
| [mdst.chain](../scripts/mdst/chain.lua) | `Chain.new(random)` 或 `Chain.load(snapshot, random)` 创建分节模型。可注入接受正整数上限的随机函数。`chain:moves()` 预览能立即连消的下标，`chain:kill(i).matches` 返回消除的各组。计分、掉落和场景实体由[调用方](relic-boss.md)持有 |
| [mdst.regimes](../scripts/mdst/regimes.lua) | 每个应用调用一次 `adapter()`，以优先级 24 注册到 `app:use`。用 `app:add("regimes", rule)` 声明规则。注册后从适配器的 `definitions` 取得按 ID 索引的定义 |
| [mdst.placers](../scripts/mdst/placers.lua) | 以优先级 42 注册，声明 `name`、`bank`、`build`、`animation` 四个字符串。需要时加载 `prefabutil`。预览与普通预制件共用名称检查和导出文件，配方的 `config.placer` 引用该名称 |

分节模型的 `layout()` 按次序返回露出体节的边号与槽位，`attacks()` 返回本轮攻击索引。`kill(index)` 接受从 1 开始的可见索引，补位、连消并返回 `removed`、`phase_changed` 和 `won`。调用者在伤害事件中更新对应 `parts[i].hp`，用 `save()` 获取独立快照。该模型目前使用长蜈的固定节数、血量和阶段表。

世界规则的 `id` 必填，可选回调为 `enter(world, state, resuming)`、`tick(world, state, players)` 和 `leave(world, state)`。[世界组件文件](../examples/relics/scripts/components/fk_regimes.lua)返回可调用的 `controller` 类表。主模拟端添加组件后调用 `Configure(definitions, players)`，第二个参数为返回玩家列表的函数。每个世界只挂一个控制器，保留 `world.fk_regime` 和 `world.fk_regime_state` 两个字段。

`CanSet(id)` 判断能否切换。`Set(id)` 先退出旧规则再进入新规则，`Set(nil)` 解除。成功后发送 `fk_regime_changed` 事件，携带 `id` 和 `resuming`。重复、未知和重入请求返回 false。读档推迟到 `OnPostInit` 恢复，此后每秒更新一次。只把可序列化数据放入 `state`，实体和定时任务留在世界上，由退出回调清理。回调抛错会向上传播，已发生的游戏效果不会自动回滚。

## 基础玩法模块

在创建应用后执行 `local kit = require("mdst.foundations")(app)` 安装六个模块，或传入数组按需安装，例如 `require("mdst.foundations")(app, { "buff", "skill" })`。返回表以模块名为键。该入口通过 `app:use` 组合模块，每个应用持有独立适配器。单独注册时也可调用各模块的 `adapter()`。不要把同一适配器实例共享给多个应用。

| 优先级 | 声明模块名 | 运行时入口 |
| --- | --- | --- |
| 21 | [persistence](persistence.md) | `kit.persistence:attach(inst, id)` 返回版本化的实体存档槽 |
| 22 | [network](network.md) | `kit.network:attach(inst, id)` 在两端按相同顺序建立字段 |
| 23 | [combat](combat.md) | `kit.combat:hit(id, attacker, target, options)` 结算，`attach(inst)` 配置目标的防御 |
| 24 | [buff](buff.md) | `kit.buff:attach(inst)` 管理增减益、层数、周期和期限 |
| 25 | [skill](skill.md) | `kit.skill:attach(inst)` 绑定被动事件并提供主动释放接口 |
| 26 | [boss](boss.md) | `kit.boss:attach(inst, id)` 在拥有生命组件的实体上调度阶段战斗 |

用 `app:add("模块名", config)` 或[链式方法](api.md)声明，最后统一 `app:finish()`。声明先于钩子和预制件注册，具体实例在实体初始化阶段挂载。运行时读取角色、时间和世界，避免在文件加载时捕获旧世界。网络字段两端创建，其他控制器只挂主模拟端。存档、网络和游戏效果各自独立，由模组显式选择需要持久化和同步的数据。

[共鸣训练场](training.md)用一个 HUD 按钮、两种主动技能和一根可保存的晶柱串联整个流程。

## 冒险模块与地图生成

在 `modmain.lua` 中用 `local kit = require("mdst.adventure")(app)` 安装七个运行时模块。第二个参数可选，例如 `{ "quest", "economy" }`。安装器先检查整个列表，遇到未知或重复模块时不修改应用。和 `mdst.foundations` 一样，每个应用有独立的适配器。两个安装器都不自动注册具体玩法。

| 优先级 | 模块 | 运行时入口 |
| --- | --- | --- |
| 27 | [装备](equipment.md)、[职业](profession.md)、[任务](quest.md)、[经济](economy.md)、[AI](ai.md) | 对相应适配器调用 `:attach(inst, id)`。由主模拟端持有控制器 |
| 28 | [副本](dungeon.md) | `kit.dungeon:attach(player, id)` 管理临时实体和关卡进度 |
| 29 | [界面](ui.md) | `kit.ui:find(controls, id)` 取得本地 HUD 实例。控件由游戏回调创建 |

[世界生成](worldgen.md) 使用 `modworldgenmain.lua` 和单独的应用。按优先级 27 安装 `mdst.worldgen`，先解析地皮再提交房间和区域。具体游戏通过地图拓扑查找生成结果，无需共享生成时的对象。

[星火远征](expedition.md) 展示跨模块协作。副本只发送通关事件，任务监听事件，城镇负责奖励，成长逻辑消费材料并更新战力。示例入口统一挂接玩家存档、同步展示字段和校验 RPC。模块之间不依赖示例的字段名。

## 交互、实体和社交

使用 `local kit = require("mdst.gameplay")(app)` 安装九个模块。第二个参数可传密集数组，例如 `{ "action", "effects" }`。全部通过 `app:use` 接入，安装列表会先整体检查。各模块的声明按下表排序，与已有模块同优先级时保留声明顺序。

| 优先级 | 模块 | 对应职责 |
| --- | --- | --- |
| 24 | [attribute、event、inventory](runtime.md)、[effects](interaction.md) | 管理多来源属性、事件和定时任务，结算背包物资，播放特效 |
| 25 | [component](runtime.md)、[action](interaction.md) | 在指定预制件上挂载组件与副本，注册玩家操作和候选收集 |
| 26 | [stategraph](interaction.md) | 绑定动作、事件、状态与时间线。引用动作要先声明并按优先级预检 |
| 27、28 | [party、dialogue](social.md) | 管理当前分片的队伍与会话。主模拟端保留真实目标和成员 |

[烽火驿站](beacon.md)展示了三个安装器共用一个应用。它从 `mdst.foundations` 补充 network，从 `mdst.adventure` 补充 ui，单独安装 placers。适配器在注册阶段才拿到最终定义，请勿在声明中立即创建实体或执行交易。

## 定位声明问题

`local report = require("mdst.inspect")(app)` 可以在任意阶段调用。它只读取应用状态，不触发预检、加载器或游戏回调。返回表可以独立修改。

- `state`、`file` 对应应用状态和预制件导出文件。`modules[name]` 记录已加载的模块、优先级 `priority` 和声明数 `count`。
- `order` 记录尚未清空的声明队列，按提交顺序排列。每项含模块名 `name`、优先级与原始 `index`。成功注册后队列会清空，不再保留业务配置。
- `claims[kind]` 是通过 `ctx:claim` 预留的 ID 数组，预检失败时可能只覆盖部分声明。`failure` 包含最近一次预检或注册失败的错误。诊断只描述框架注册，不追踪游戏运行期回调。
