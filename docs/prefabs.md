# 预制件与物品

`app:prefabs():new(config)` 声明一个预制件。`config` 可以省略，链式方法会更新同一份配置。`prefab_name` 是注册用的内部 ID，建议以模组名开头。`name` 是给玩家看的名称。

## 从一个可拾取的物品开始

假设模组已提供自己的动画和物品图集。文件相对模组根目录，图集中应有 `garden_pin.tex`。请按导出的资源替换下面的 bank、build、动画和文件名。

```lua
local app = require("mdst").new(env, { speed = 1.1 }):prefab_file("garden_items")

app:prefabs():new({ prefab_name = "garden_pin" })
    :set_info("叶片别针", "把两片叶子别在一起。")
    :set_assets({
        Asset("ANIM", "anim/garden_pin.zip"),
        Asset("ATLAS", "images/inventoryimages/garden_pin.xml"),
        Asset("IMAGE", "images/inventoryimages/garden_pin.tex"),
    })
    :set_bank("garden_pin")
    :set_build("garden_pin")
    :set_animation("idle", true)
    :set_inventory_item("images/inventoryimages/garden_pin.xml", "garden_pin")
    :set_equippable(GLOBAL.EQUIPSLOTS.BODY)
    :add_component("equippable", function(component, inst, config, args)
        component.walkspeedmult = args.speed
    end)
    :finish()

app:finish()
```

在 `scripts/prefabs/garden_items.lua` 中返回本次声明的预制件。框架会将 `garden_items` 追加到 `PrefabFiles`，无需再手动填写。请为每个模组选用独有的文件名。

```lua
return require("mdst").export("garden_items")
```

装备外观需要模组自己的贴图和回调。如果只做普通物品，去掉上例的 `set_equippable` 和 `add_component` 两步即可。若需要制作入口，另行声明同名配方。

## 每次生成时的执行顺序

1. 调用 `CreateEntity()`，按开关依次创建 Transform、AnimState、SoundEmitter、Network。
2. 处理物品物理、动画、标签，调用 `common_postinit(inst, config, args)`。两端都走到这里。需要同步的网络变量请在此阶段创建。
3. 启用网络时调用 `inst.entity:SetPristine()`。读取当前 `TheWorld.ismastersim`。客户端直接返回实体。
4. 主模拟端初始化物品和装备组件，按声明顺序添加其他组件并执行各自的初始化函数，最后调用 `master_postinit(inst, config, args)`。

`args` 来自应用，`config` 是该预制件的共享配置，请视为只读。把每个实例独有的状态存在 `inst` 或组件里。关闭网络仅跳过 Network 和 SetPristine，主模拟端检查仍然生效。

## 配置和方法速查

| 链式方法 | 配置字段 | 语义 |
| --- | --- | --- |
| `set_prefab_name(id)` | `prefab_name` | 必填。小写字母或下划线开头，后续允许数字 |
| `set_name(name)`、`set_describe(describe)` | `name`、`describe` | 分别设置名称或描述 |
| `set_loop(on)` | `loop` | 单独调整循环播放，放在 `set_animation` 之后 |
| `set_info(name, describe)` | `name`、`describe` | 分别写入 `STRINGS.NAMES` 和 `STRINGS.CHARACTERS.GENERIC.DESCRIBE`，均可单独提供 |
| `add_asset(asset)`、`add_prefab(id)`、`add_tag(tag)` | `assets`、`prefabs`、`tags` | 每次追加一项，保留模板内容 |
| `set_assets(list)` | `assets` | 交给该 Prefab 的 Asset 数组 |
| `set_prefabs(list)` | `prefabs` | 交给该 Prefab 的依赖 ID 数组 |
| `set_tags(list)` | `tags` | 在两端添加的字符串标签数组 |
| `set_transform(on)`、`set_anim_state(on)`、`set_network(on)` | `transform`、`anim_state`、`network` | 布尔开关，默认均开 |
| `set_sound_emitter(on)` | `sound_emitter` | 创建 SoundEmitter，默认关 |
| `set_bank(name)`、`set_banks(name)` | `banks` | 同一方法的两种拼写，调用 `AnimState:SetBank` |
| `set_build(name)` | `build` | 调用 `AnimState:SetBuild` |
| `set_animation(name, loop)` | `animation`、`loop` | 播放动画，默认不循环。动画相关配置都要求启用 AnimState |
| `set_inventory_item(atlas, image)` | `inventory_item = true`、`inventory_item_atlas_name`、`inventory_item_image` | 启用物品物理，自动添加 inspectable 和 inventoryitem。atlas 和 image 都可省略。image 不带 .tex |
| `set_inventory_item_atlas_name(atlas)` | `inventory_item_atlas_name` | 兼容旧用法，确保 inventoryitem 存在并设置图集，单独调用不会添加物理 |
| `set_equippable(slot, on_equip, on_unequip)` | `equippable = { slot = ..., on_equip = ..., on_unequip = ... }` | 自动启用物品和 equippable。三个参数均可选，槽位默认沿用游戏设置。两个回调直接传给引擎，签名为 `(inst, owner, ...)` |
| `set_component(list)` | `component` | 追加组件名数组，也接受单个字符串。数组元素可写成 `{ name = "...", init = fn }` |
| `add_component(name, init)` | 同上 | 追加一个组件及可选初始化函数 `init(component, inst, config, args)` |
| `set_common_postinit(fn)` | `common_postinit` | 两端执行，适合放标签、外观、网络变量 |
| `set_master_postinit(fn)`、`set_fn(fn)` | `master_postinit` | 组件就绪后在主模拟端执行。旧的 `set_fn` 现在也遵循这条边界 |

## 组件组合与原生工厂

每个组件只允许显式声明一次。物品预设或其他组件已自动创建的组件会被复用，可用 `add_component` 补充配置。某个初始化函数依赖其他组件时，请先声明依赖，或在 `master_postinit` 里完成跨组件设置。例如，在一个已调用 `set_inventory_item` 的构建器上设置堆叠上限。

```lua
builder:add_component("stackable", function(component)
    component.maxsize = GLOBAL.TUNING.STACK_SIZE_SMALLITEM
end)
```

堆叠大小须使用游戏可同步的档位。组件名和资源是否真实存在仍需进游戏验证。

已有完整构造函数时，可使用 `app:prefabs():new():set_prefab_name("garden_fx"):set_factory(make_fx)` 或 `app:prefabs():new({ prefab_name = "garden_fx", fn = make_fx })`。这里的表字段 `fn` 保留旧版原生工厂语义，直接交给 Prefab，须自行创建并返回实体，处理网络和客户端分支。此模式仅使用名称、描述、资源和依赖等注册信息。不要再配置自动实体构建步骤或调用 `set_fn`。

## 联机检查

在主机与远程客户端同时观察一个新生成的物品，检查地面动画和图标。分别用两名玩家拾取、装备、卸下和丢弃。确认客户端上没有主模拟端组件报错，装备回调没有重复叠加效果。保存、重新加载后再次检查物品和装备状态。离线单测仅模拟调用顺序，无法检验资源文件或游戏网络复制。

相关引擎行为可参考 [Klei 社区的客户端初始化讨论](https://kleiforums.com/forums/topic/73845-prefab-only-not-showing-up-when-i-have-caves-enabled/)、[inventoryitem](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/components/inventoryitem.lua) 和 [stackable_replica](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/components/stackable_replica.lua) 的公开脚本镜像。实际行为以目标游戏版本为准。
