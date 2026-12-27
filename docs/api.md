# 两种声明 API

[回到首页](../README.md) · [应用生命周期](architecture.md) · [升级与发布](migration.md) · [字段检查与编辑器补全](tools.md#配置字段检查)

**配置表**适合集中管理数据。**链式调用**适合按步骤构建声明，例如在不同条件下添加技能消耗或副本房间。两种方式都进入同一队列，共用预检、优先级和注册函数。一个应用内可以混用，避免把同一个 ID 声明两次。

## 同一招技能

以下两段分别放入 `modmain.lua` 都可以注册 `pulse`。任选一段。在主模拟端创建角色或其他施法者时，用 `kit.skill:attach(inst)` 获取控制器，然后调用 `controller:cast("pulse")`。见[技能回调和冷却](skill.md)。

### 配置表

```lua
local app = require("mdst").new(env)
local kit = require("mdst.foundations")(app, { "skill" })

app:add("skill", {
    id = "pulse", cooldown = 2, persist = false,
    cost = { hunger = 1 },
    cast = function(inst) inst:PushEvent("garden_pulse") end,
})
app:finish()
return kit
```

### 链式调用

```lua
local app = require("mdst").new(env)
local kit = require("mdst.foundations")(app, { "skill" })

app:skill():new()
    :set_id("pulse")
    :set_cooldown(2)
    :set_persist(false)
    :add_cost("hunger", 1)
    :set_cast(function(inst) inst:PushEvent("garden_pulse") end)
    :finish()

app:finish()
return kit
```

`app:skill()` 和 `app:module("skill")` 等价。先安装可选模块，调用 `:new()` 时声明就已入队。构建器的 `:finish()` 返回应用，最后的 `app:finish()` 统一提交。`kit.skill` 始终是运行时适配器。

## 批量声明与复用

```lua
local app = require("mdst").new(env)
app:add_many("strings", {
    { path = { "NAMES", "GARDEN_SEED" }, text = "花种" },
    { path = { "NAMES", "GARDEN_LEAF" }, text = "嫩叶" },
})
app:finish()
```

- `app:add_many(name, configs)` 接受连续编号的数组，返回应用。数组不连续或元素不是表时，该批次不会入队。内容在统一预检时校验。错误序号沿用整个应用的原始声明顺序。
- `:new(template)` 和 `app:add` 都浅拷贝顶层。`:set_字段(value)` 替换对应值，保留显式的 `false`。嵌套表和引擎对象应视为只读。
- 列表使用 `:add_field(spec)` 等方法按顺序追加。映射使用 `:add_cost("hunger", 1)` 等方法，键重复会立即报错。两者写入前都复制对应集合。已有大量数据时可以一次性调用 `:set_fields(list)`。
- 模块的 `prepare` 负责类型、取值、依赖和重名检查。新增链式方法不会放宽服务端权限、RPC 守卫或存档版本校验。

## 方法速查

下表列出方法后缀。第二列加 `set_`，第三、四列加 `add_`。例如 `network` 的 `fields` 对应 `:set_fields(list)`，`field` 对应 `:add_field({ name = "hp", type = "ushortint" })`。映射的键由模块决定，`migration` 使用旧版本号，`role` 使用职业 ID。

| 模块 | 整体设置 | 追加一项 | 按键添加 |
| --- | --- | --- | --- |
| [resources](modules.md) | assets minimap inventory | asset map icon | — |
| [strings](modules.md) | path text translations | — | translation |
| [hooks](modules.md) | kind side target fn | — | — |
| [rpc](modules.md) | to namespace name guard fn params interval | param | — |
| [cooking](modules.md) | names tags cancook candry recipe cookers | name cooker | tag |
| [placers](architecture.md) | name bank build animation | — | — |
| [regimes](architecture.md) | id enter tick leave | — | — |
| [network](network.md) | id namespace fields | field | — |
| [persistence](persistence.md) | id version defaults migrations save load validate on_error protect_load | — | migration |
| [boss](boss.md) | id range auto_target enrage_after enrage_multiplier can_target on_phase on_enrage on_victory phases skills | phase | skill |
| [buff](buff.md) | id max_stacks policy kind duration interval can_apply on_change on_tick dispellable persist remove_on_death | — | — |
| [combat](combat.md) | id damage crit_chance crit_multiplier penetration element mode guard stimuli | — | — |
| [skill](skill.md) | id cast can_cast event cooldown enabled persist cost | — | cost |
| [profession](profession.md) | id start xp roles on_change | level | role |
| [equipment](equipment.md) | id items sets gems affixes pay on_change | — | item set gem affix |
| [quest](quest.md) | id objectives repeatable can_accept can_claim reward on_change | objective | — |
| [economy](economy.md) | id coins goods refresh can_trade on_trade | good | — |
| [ai](ai.md) | id range interval manual candidates filter score states initial | — | state |
| [dungeon](dungeon.md) | id radius repeatable can_enter on_fail reward rooms | room | — |
| [ui](ui.md) | id title icon x y width columns interval open pages rows actions meter list group scale anchor wake events | page row action event | — |
| [worldgen](worldgen.md) | id tiles rooms tasks patches | tile room task patch | — |
| [action](interaction.md) | id label kind component right priority distance range invalid_hold_action available guard perform graphs | graph | — |
| [stategraph](interaction.md) | graph states events handlers | state event handler | — |
| [effects](interaction.md) | id prefab side offset follow scale duration sound configure | — | — |
| [component](runtime.md) | id replica prefabs init cleanup | prefab | — |
| [event](runtime.md) | id side listeners timers | listener timer | — |
| [attribute](runtime.md) | id base min max on_change | — | — |
| [inventory](runtime.md) | id costs rewards guard on_success | — | cost reward |
| [dialogue](social.md) | id start nodes range timeout guard on_change | — | node |
| [party](social.md) | id limit timeout eligible on_change | — | — |

以下四个模块还提供专用方法，可在各自指南中查阅对照表。

| 模块 | 常用方法 |
| --- | --- |
| [角色](character.md) | `:set_info(name, gender)`、`:set_status(health, hunger, sanity)`、`:set_start_items(items)` |
| [预制件](prefabs.md) | `:set_info(name, describe)`、`:set_animation(name, loop)`、`:add_component(name, init)`、`:add_asset(asset)`、`:add_prefab(id)`、`:add_tag(tag)`、`:set_factory(fn)` |
| [配方](recipes.md) | `:add_ingredient(name, amount)`、`:set_config(config)`、`:set_filters(filters)`、`:add_filter(filter)` |
| [制作分类](recipes.md) | `:set_name(name)`、`:set_icon(atlas, image, size)` |

## 在八个示例中切换

在模组配置中选择「示例 API 写法」，重新载入世界。专服可在对应模组的 `configuration_options` 中设置 `api_style = "chain"` 或 `api_style = "table"`。保持两端版本一致。地图生成用独立入口，已有世界不会重新生成地皮。新建世界可以验证两种生成路径。

| 示例 | 建议对照的源文件 |
| --- | --- |
| 蛾灯守夜人 | [声明入口](../examples/vigil/scripts/fk_vigil/main.lua)、[物品和配方](../examples/vigil/scripts/fk_vigil/content.lua)、[四页面板](../examples/vigil/scripts/fk_vigil/panel.lua) |
| 咔哒蒸汽社 | [建筑、工序与联机换档](../examples/automation/scripts/fk_automation/machines.lua) |
| 烽火驿站 | [交互和特效](../examples/beacon/scripts/fk_beacon/interaction.lua)、[交易](../examples/beacon/scripts/fk_beacon/runtime.lua)、[对话和组队](../examples/beacon/scripts/fk_beacon/social.lua) |
| 彩石工坊 | [路标石与配方](../examples/workshop/modmain.lua)，适合从这里开始 |
| 共鸣训练场 | [三个技能与批量声明](../examples/training/scripts/fk_training/player.lua)、[晶柱阶段](../examples/training/scripts/fk_training/guardian.lua) |
| 星火远征 | [装备和职业](../examples/expedition/scripts/fk_expedition/growth.lua)、[界面](../examples/expedition/scripts/fk_expedition/panel.lua)、[生成世界](../examples/expedition/modworldgenmain.lua) |
| 遗迹回响 | [祭坛、配方和建筑预览](../examples/relics/scripts/fk_relics/altar.lua)、[天气](../examples/relics/scripts/fk_relics/weather.lua) |
| 档案馆试炼 | [解密台钩子](../examples/relics/scripts/fk_relics/boss.lua)、[护符](../examples/relics/scripts/fk_relics/boss/rewards.lua)，与遗迹回响共享战斗逻辑 |

运行 `lua5.1 tests/run.lua builders dual` 验证两种写法的配置字段、回调来源、优先级和顺序。`make check` 还会按两种写法分别加载八个成品包。

## 给自己的模块提供链式方法

在适配器的 `methods` 字段使用 [mdst.methods](../scripts/mdst/methods.lua)。第一个参数是空格分隔的公开字段，第二个参数和第三个参数分别声明列表和映射的追加方法。自定义校验和注册仍放在 `prepare` 返回的两阶段流程中。

```lua
local app = require("mdst").new(env)
local methods = require("mdst.methods")("id lines labels", { line = "lines" }, { label = "labels" })
local greetings = {}
app:use("greeting", {
    methods = methods,
    prepare = function(ctx, config)
        ctx:claim("greeting", require("mdst.check").id(config.id, "greeting.id"))
        return function() greetings[config.id] = config end
    end,
})
app:greeting():new():set_id("hello"):add_line("欢迎"):add_label("zh", "问候"):finish()
app:finish()
return greetings
```

扩展只影响当前应用。扩展名与应用成员冲突时，使用 `app:module(name)`。自定义复杂方法可直接写入生成的 `methods` 表，操作 `self.config` 后返回 `self`。
