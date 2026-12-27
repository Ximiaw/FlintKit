# 角色与基础皮肤

`app:character():new(config)` 声明一个角色。也可用 `app:add("character", config)` 一次提交表。角色 ID 和自动生成的 `<id>_none` 皮肤 ID 都占用预制件名称，建议加模组前缀。

## 声明示例

以下片段展示已有角色资源时如何接入。请替换成自己的动画、图集和贴图。实际发布还需补齐选人画像、名字、头像、存档槽等对应界面资源。

```lua
local app = require("mdst").new(env, { hunger_rate = 0.8 }):prefab_file("garden_people")

app:character():new()
    :set_info("garden_ember", "FEMALE")
    :set_monicker("余烬")
    :set_profile({
        title = "巡夜人",
        description = "* 饥饿速度较慢\n* 变成幽灵后移动更快",
        quote = "再走一圈就天亮了。",
    })
    :set_status(120, 160, 180)
    :set_tags({ "garden_nightwatch" })
    :set_start_items({ "twigs", "twigs", "torch" })
    :set_ghost_speed_mul(1.25)
    :set_assets({
        Asset("ATLAS", "images/map_icons/garden_ember.xml"),
        Asset("IMAGE", "images/map_icons/garden_ember.tex"),
    })
    :set_mini_map_icon("images/map_icons/garden_ember.xml", "garden_ember.png")
    :set_skin_assets({
        Asset("ANIM", "anim/garden_ember.zip"),
        Asset("ANIM", "anim/ghost_garden_ember_build.zip"),
    })
    :set_player_master_postinit(function(inst, config, args)
        inst.components.hunger:SetRate(GLOBAL.TUNING.WILSON_HUNGER_RATE * args.hunger_rate)
    end)
    :finish()

app:finish()
```

在 `scripts/prefabs/garden_people.lua` 中一次返回角色和基础皮肤。若和其他预制件共用同一应用，只需要一个这样的文件，详见[加载方式](architecture.md#两种预制件注册方式)。

```lua
return require("mdst").export("garden_people")
```

## 角色信息和初始化

| 方法 | 配置字段 | 说明 |
| --- | --- | --- |
| `set_info(name, gender, modes)` | `name`、`gender`、`modes` | 必填内部 ID 由小写字母、数字、下划线组成，首位不能是数字。性别默认 `NEUTRAL`，可选模式表原样交给 `AddModCharacter` |
| `set_monicker(text)` | `monicker` | 默认 ID。写入 `STRINGS.NAMES[大写ID]` 和 `STRINGS.CHARACTER_NAMES[id]` |
| `set_profile(t)` | `profile` | 可选 `title`、`description`、`quote`、`aboutme`、`survivability`，对应选人页标题、特性、引语、简介和生存难度 |
| `set_status(health, hunger, sanity)` | `status = { health = …, hunger = …, sanity = … }` | 各项须为正数，省略的项取 `TUNING.WILSON_*`。同时写入 `TUNING.<大写ID>_*` 并设置组件上限 |
| `set_assets(list)` | `assets` | 模组级 Asset 数组，如画像和图标 |
| `set_player_assets(list)` | `player_assets` | 角色预制件专用 Asset 数组 |
| `set_player_prefabs(list)` | `player_prefabs` | 预加载的依赖 ID 数组，自动合并各模式初始物品并去重 |
| `set_mini_map_icon(atlas, icon)` | `mini_map_icon`、`icon` | `.xml` 路径交给 `AddMinimapAtlas`，图集中的元素名交给 `MiniMapEntity:SetIcon`，默认 `<id>.png` |
| `set_tags(list)` | `tags` | 两端都会添加角色 ID 标签和这里的额外标签 |
| `set_player_common_postinit(fn)` | `player_common_postinit` | 标签和图标就绪后在两端执行 |
| `set_player_master_postinit(fn)` | `player_master_postinit` | 属性、战斗、初始物品与幽灵事件设置好后在主模拟端执行 |
| `set_ghost_speed_mul(n)` | `ghost_speed_mul` | 非负倍率。订阅变身和复活事件，不覆盖 `OnLoad` 或 `OnNewSpawn` |

两种初始化回调均接收 `(inst, config, args)`。把单个玩家的运行时状态放在 `inst` 或组件上。所有实例共享声明配置和应用参数。内置行为自动安装，无需调用空的 `set_player_*_postinit()`。两端分工由游戏的 [player_common.lua](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/prefabs/player_common.lua) 控制。

## 初始物品

`set_start_items(list)` 设置 `start_items`。推荐使用有序 ID 数组，重复 ID 表示多份。旧版图标映射仍受支持，每个 ID 发一份，按 ID 排序，并写入全局 `TUNING.STARTING_ITEM_IMAGE_OVERRIDE`。

```lua
builder:set_start_items({
    garden_pin = { atlas = "images/inventoryimages/garden_pin.xml", image = "garden_pin.tex" },
})
builder:set_start_items_by_mode({ endless = { "twigs", "flint" }, wilderness = {} })
```

`set_start_items_by_mode(table)` 设置 `start_items_by_mode`，键为游戏模式名，值为物品 ID 数组。模式键统一转大写写入 `TUNING.GAMEMODE_STARTING_ITEMS`。`start_items` 已占用 `DEFAULT` 时不能再次指定该键。未匹配模式时回退到默认清单，空数组可显式取消该模式的默认物品。每次创建角色时复制当前模式的清单至 `inst.starting_inventory`，交给游戏在新生时发放。读档不会因初始化再次生成物品。

## 战斗

仅覆盖显式设置的参数。以下字段均位于 `config.combat`。

| 方法 | 子字段 | 说明 |
| --- | --- | --- |
| `set_combat_mul(n)` | `mul` | 伤害倍率，非负 |
| `set_combat_bonus(n)` | `bonus` | 固定伤害加成，写入 `damagebonus` |
| `set_combat_hand(n)` | `hand` | 空手伤害，非负 |
| `set_combat_frequency(seconds)` | `frequency` | 正数，攻击间隔秒数 |
| `set_combat_range(attack, hit)` | `range.attack`、`range.hit` | 非负，命中距离默认同攻击距离 |
| `set_combat_aoe(range, percent, filter)` | `aoe.range`、`aoe.percent`、`aoe.areahitcheck` | 半径和倍率非负。倍率可省略，0.5 表示一半伤害 |
| `set_aoe_enable(on)` | `aoe.on` | 布尔值，显式控制范围伤害开关。单独开启不会创建半径 |

过滤函数采用 [Combat:DoAreaAttack](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/components/combat.lua) 的参数顺序，返回真才允许命中。省略过滤函数时使用引擎判断。

```lua
builder:set_combat_aoe(2, 0.5, function(candidate, attacker, config, args)
    return not candidate:HasTag("player")
end):set_aoe_enable(true)
```

## 基础皮肤

默认通过 [CreatePrefabSkin](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/prefabskin.lua) 创建 `<id>_none`，类型为 `base`。若由外部预制件文件提供该皮肤，可在 `:new` 中指定 `skin = false`。以下字段均位于 `config.skin`。

| 方法 | 子字段 | 说明 |
| --- | --- | --- |
| `set_skin_assets(list)` | `assets` | 基础皮肤资源，也追加至模组 Assets |
| `set_skin_tags(list)` | `tags` | 自动补齐大写 ID 和 `CHARACTER`，去重后传给 `skin_tags` |
| `set_skin_base_prefab(id)` | `base_prefab` | 默认角色 ID |
| `set_skin_normal(build)` | `skins.normal_skin` | 默认角色 ID |
| `set_skin_ghost(build)` | `skins.ghost_skin` | 默认 `ghost_<id>_build` |
| `set_skin(table, append)` | `skins` | 替换 build 映射，传入 `true` 时按键合并；缺失的普通和幽灵 build 仍会补默认值 |
| `set_skip_item_gen(on)`、`set_skip_giftable_gen(on)` | `skip_item_gen`、`skip_giftable_gen` | 兼容旧配置，默认均为 true，显式 false 会原样传递。这些参数的效果取决于游戏版本 |

## 进游戏验证

先在选人页检查姓名、画像、三维和物品图标，再让主机和客户端分别加入。检查地图图标、初始物品数量、变身和复活后的外观与速度。保存退出后重连，确认背包没有重复发放，并在另一个模式检查物品清单。离线测试使用模拟接口，无法验证贴图、动画、界面排版或实际网络同步。
