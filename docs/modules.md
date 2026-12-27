# 资源、游戏回调、网络与烹饪

[回到首页](../README.md) · [执行顺序](architecture.md#执行顺序)

下面的片段放在 `local app = require("mdst").new(env, { locale = "zh" })` 和 `app:finish()` 之间。发送消息的代码需要在完成注册后执行。这些模块同时支持 `app:add(name, config)` 和链式声明。按[方法速查](api.md#方法速查)对照字段即可，例如 `app:hooks():new():set_kind("player"):set_fn(on_player):finish()`。

## 资源与文案

```lua
app:add("resources", {
    assets = {
        Asset("ATLAS", "images/garden.xml"),
        Asset("IMAGE", "images/garden.tex"),
    },
    minimap = { "images/garden.xml" },
    inventory = { { atlas = "images/garden.xml", image = "garden_pin.tex" } },
})

app:add("strings", {
    path = { "UI", "GARDEN", "TITLE" },
    text = "Garden",
    translations = { zh = "花园", ja = "庭" },
})
```

资源路径相对模组根目录，上例需提供相应的图集、纹理和元素。可以分开声明，至少传一个字段。

- `assets` 是 Asset 对象数组，追加至已有的 `env.Assets`。相同对象在应用内只追加一次，两个独立创建的对象仍视为两项。
- `minimap` 是 XML 路径数组，通过 `AddMinimapAtlas` 注册，同一路径只注册一次。
- `inventory` 是图集和图片名的配对数组，通过 `RegisterInventoryItemAtlas` 注册。同一图片名不可重复注册。这里的图片名带 `.tex`，物品组件的 `imagename` 不带扩展名。

文案路径直接从 `STRINGS` 下开始，数组里的每一项对应一层键，不按句点拆分。框架根据 `args.locale` 精确匹配翻译，未指定或未命中时使用必填的 `text`。由模组决定如何选择语言。已有字符串可以替换，已有子树不会被字符串覆盖。同一应用的两条声明不能写同一路径，包括其他模块自动生成的文案。例如要给物品名做翻译，可以只提供 `prefab_name`，再单独声明 `{ "NAMES", "GARDEN_PIN" }`。

## 游戏回调

```lua
app:add("hooks", {
    kind = "prefab",
    target = "garden_pin",
    side = "master",
    fn = function(inst)
        inst:ListenForEvent("onputininventory", function(item)
            item:PushEvent("garden_pin_collected")
        end)
    end,
})
```

`fn` 接收原生 API 提供的全部参数。需要额外配置时可用闭包捕获。相同目标允许安装多个回调，按声明顺序提交。部分 API 在注册时就会对已有对象调用回调。

| kind | target | 对应 API |
| --- | --- | --- |
| prefab | 预制件 ID | AddPrefabPostInit |
| any_prefab | 省略 | AddPrefabPostInitAny |
| player | 省略 | AddPlayerPostInit |
| component | 组件 ID | AddComponentPostInit |
| stategraph | 状态图名 | AddStategraphPostInit |
| brain | AI 名 | AddBrainPostInit |
| class | 类模块路径 | AddClassPostConstruct |
| recipe | 配方 ID | AddRecipePostInit |
| any_recipe | 省略 | AddRecipePostInitAny |
| sim | 省略 | AddSimPostInit |
| game | 省略 | AddGamePostInit |

只有 `prefab`、`any_prefab` 和 `player` 支持 `side`。省略表示两端都执行。`master` 表示主模拟端，`client` 表示非主模拟端。判断发生在回调触发时，不能以此判断是否有本地图形界面。尽量选择带目标的回调，避免对每个实体都做昂贵的检查。

## 跨端消息

```lua
app:add("rpc", {
    to = "server",
    name = "set_marker",
    guard = function(player, enabled)
        return player and player:IsValid() and type(enabled) == "boolean"
    end,
    fn = function(player, enabled)
        player:PushEvent("garden_marker_changed", { enabled = enabled })
    end,
})
```

所有端按相同顺序安装处理函数。`to` 指接收方，`name` 是小写 ID。`namespace` 可选，默认取 `env.modname`。三个字段共同决定唯一性。`guard` 和 `fn` 的参数顺序遵循游戏，前者返回假值时丢弃这条消息。客户端传入的数据需要在主模拟端验证。涉及物品、位置或消耗的操作还应核对权限、当前状态和频率。

应用完成注册后，从对应端的运行期回调中调用下列方法。第二个参数为命名空间，使用默认值时传 `nil`。

| 调用 | 去向 |
| --- | --- |
| `app:send("server", nil, "set_marker", true)` | 客户端发往服务端，处理函数由游戏传入玩家 |
| `app:send("client", nil, "marker_state", userid, true)` | 服务端发往指定客户端 |
| `app:send("shard", "garden", "sync_day", shardid, day)` | 发送到目标分片，使用自定义命名空间 |

后两个例子需要另外声明相应的接收函数。框架调用匹配的 Get、Send 接口并转发参数，不提供消息持久化、自动重试或复杂对象序列化。参数类型及收件人格式以游戏版本为准。

## 食材与料理

```lua
app:add("cooking", {
    names = { "garden_berry" },
    tags = { fruit = 0.5 },
    cancook = true,
    candry = false,
})

app:add("cooking", {
    cookers = { "cookpot", "portablecookpot" },
    recipe = {
        name = "garden_puree",
        test = function(cooker, names, tags)
            return (names.garden_berry or 0) >= 2 and (tags.meat or 0) == 0
        end,
        priority = 10,
        weight = 1,
        cooktime = 1,
        foodtype = GLOBAL.FOODTYPE.VEGGIE,
        health = 5, hunger = 20, sanity = 5,
        perishtime = TUNING.PERISH_FAST,
    },
})
```

食材声明传入非空的 `names` 数组、数值标签表 `tags`，以及可选的 `cancook` 和 `candry`，由 `AddIngredientValues` 处理。

料理声明要求 `recipe.name` 和 `recipe.test`。同优先级的候选料理按 `recipe.weight` 加权选择，省略时框架填入 1，显式数值原样保留。省略 `cookers` 时仅注册普通烹饪锅。每个厨具接收一份浅拷贝的配方，同一厨具不能重复注册同名料理。

框架仅注册判定规则。上例的食材、料理产物、可食用组件、贴图和锅内表现需要模组自行提供。食材与料理按声明顺序注册，建议先写食材。可对照公开脚本镜像中的 [modutil.lua](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/scripts/modutil.lua) 查看各模块使用的原生函数。

## 服务端 RPC 入参约束

发送给服务器的 RPC 可选用 `params` 和 `interval`。例如下面的入口只接受两个整数，且同一玩家对本入口每 0.15 秒最多通过一次格式检查后进入业务守卫。

```lua
app:rpc():new():set_to("server"):set_name("choose")
    :add_param({ type = "integer", min = 1, max = 5 })
    :add_param({ type = "integer", min = 1, max = 2147483647 })
    :set_interval(.15)
    :set_guard(function(p) return not p:HasTag("playerghost") end)
    :set_fn(function(p, index, revision)
        return kit.dialogue:choose(p, revision, index)
    end)
    :finish()
```

配置表可直接传 `params = { { type = "boolean" } }`。只检查玩家之后的参数，数量必须完全一致。空数组表示零参数，省略表示不做格式约束。类型可选 `integer`、`number`、`string`、`boolean`。数值必须有限，字符串不允许 NUL，`min`、`max` 含端点，字符串按字节计。布尔值不支持边界。

启用任一约束会先检查玩家有效性。格式通过后按玩家实体和入口分别限频，使用 `GetTime()` 的模拟秒数。守卫拒绝也会消耗本次间隔。参数、间隔和守卫均不能替代业务状态检查，示例还在[对话模块](social.md)核验版本和距离。省略两字段时沿用原转发语义。客户端和分片接收入口使用自己的 `guard`。
