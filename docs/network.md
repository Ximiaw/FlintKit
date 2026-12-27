# Network · 网络变量与同步

[架构与扩展](architecture.md) · [预制件初始化顺序](prefabs.md#每次生成时的执行顺序) · [RPC](modules.md#跨端消息)

用 `mdst.network` 为联网实体声明一组 DST 网络变量。主模拟端更新数值，引擎把变化同步给可见该实体的客户端。客户端可以读取和监听。玩家点击等请求走 RPC，服务端验证后再改网络变量。需要跨存档保留的值另行保存，读档时在主模拟端重新写入。

## 从一个同步外观开始

下面的最小示例让同一预制件在所有端按蓄力值变色。实际模组可在角色的公共初始化或已有物品的 `common_postinit` 中调用 `net:attach`。示例复用游戏自带宝石外观，无需复制资源。

`modmain.lua`

```lua
local app = require("mdst").new(env):prefab_file("garden_items")
local net = require("mdst.network").adapter()
app:use("network", net, 22)
app:add("network", {
    id = "gem", namespace = "garden",
    fields = {
        { name = "charge", type = "tinybyte", default = 0 },
        { name = "ready", type = "bool", default = false },
        { name = "spark", type = "event" },
    },
})

app:add("prefabs", {
    prefab_name = "garden_meter", prefabs = { "redgem" },
    banks = "gems", build = "gems", animation = "redgem_idle", loop = true,
    common_postinit = function(inst)
        local meter = net:attach(inst, "gem")
        meter:watch("charge", function(target, value)
            target.AnimState:SetMultColour(1, 1 - value / 8, 1, 1)
        end, true)
    end,
    master_postinit = function(inst)
        local meter = net:find(inst, "gem")
        meter:update({ charge = 5, ready = true })
    end,
})
app:finish()
```

`scripts/prefabs/garden_items.lua`

```lua
return require("mdst").export("garden_items")
```

使用 `require("mdst.foundations")(app)` 时，直接取返回值的 `network` 适配器，省去上面的 `adapter()` 和 `app:use`。优先级 22 让网络声明先于实体钩子与预制件注册。另见训练场的[晶柱](../examples/training/scripts/fk_training/guardian.lua)和[玩家](../examples/training/scripts/fk_training/player.lua)。

## 两端必须一致

- 每个应用新建一个适配器。`id` 在应用内唯一，`fields` 是按创建顺序排列的非空连续数组。字段名 `name` 不能重复。两端使用同一个版本的模组，在 `modinfo.lua` 设置 `all_clients_require_mod = true`。
- 每个预制件在两端创建**相同数量、类型、顺序和名称**的变量。不要按客户端语言、是否为本地玩家、存档数据或世界状态增删字段。不要用 `pairs` 决定挂载顺序。布局改变后双方都要重启。
- `namespace` 默认取 `env.modname`，缺失时回退到 `mdst`。推荐显式指定模组独有的固定前缀。变量名为 `mdst.<namespace>.<id>.<name>`。同一实体上多个不同适配器使用同一路径会报错。
- 自定义实体在 `AddNetwork` 后、`SetPristine` 前挂载。自定义角色可用 `set_player_common_postinit`。改造原版玩家时使用双端 `kind = "player"` 钩子，不指定 `side`。该钩子在原版工厂返回后执行，需要实际联机验证。状态写入再单独判断主模拟端。
- 引擎即使尚未把实体同步给客户端，主模拟端也能正常写入。客户端首次读取可能看到原生零值，收到更新后再由监听器刷新。组件、界面和本地玩家可能还未就绪，公共初始化只应使用当下已就绪的对象。

## 变量类型

| `type` | 写入要求 |
| --- | --- |
| `bool` | 布尔值。显式的 `false` 会被保留 |
| `tinybyte`、`smallbyte`、`byte` | 整数，范围分别为 0–7、0–63、0–255 |
| `shortint`、`ushortint` | 整数，范围分别为 −32767–32767、0–65535 |
| `int`、`uint` | 整数，范围分别为 −2147483647–2147483647、0–4294967295 |
| `float` | 绝对值不超过 3.402823466 × 10³⁸ 的有限数。引擎按单精度保存 |
| `string`、`hash` | 不含 NUL 的字符串，允许空串。前者读取字符串，后者只读取引擎哈希值 |
| `entity` | 已取得网络标识的有效联网实体，或用 `set(name, nil)` 清除。客户端引用可能暂时不可见 |
| `bytearray`、`smallbytearray`、`ushortarray` | 最多 31 项的连续整数数组，各元素上限分别为 255、63、65535，下限为 0 |
| `event` | 一次性无参数通知，使用 `push` 发送，使用 `watch` 接收 |

`default` 仅在主模拟端首次创建时设置，省略时沿用原生初始值。`event` 与 `entity` 不支持默认值。避免频繁刷新长字符串和数组。进度、开关、层数宜选能覆盖范围的最小整数或布尔类型。

## 运行期接口

| 调用 | 语义 |
| --- | --- |
| `net:attach(inst, id)` | 返回状态对象。重复挂载同一声明复用原对象，不重复创建底层变量 |
| `net:find(inst, id)` | 无副作用地取得状态。未挂载或解绑后返回 nil |
| `state:get(name)` | 读取原生值。数组返回独立副本 |
| `state:snapshot()` | 当前各字段组成的表，省略事件与值为 nil 的字段。实体引用与哈希值不适合直接回写存档 |
| `state:set(name, value)` | 主模拟端校验并设置单个字段 |
| `state:update(patch)` | 先验证全部键值，再按声明顺序写入。错名、错类型、越界会在写入前抛错。各字段由引擎独立同步 |
| `state:push(name)` | 主模拟端发出事件。迟加入的客户端不会收到历史事件 |
| `state:watch(name, fn, immediate)` | 订阅脏事件并返回取消函数。值变化回调为 `fn(inst, current, previous)`。传 `true` 立即执行一次，此时旧值为 nil。事件回调为 `fn(inst)`，不可立即执行 |
| `state:detach()` | 移除本状态全部监听，实体移除时自动调用。存活实体可以重新挂载，保留原值与底层变量，需重新订阅 |

三种写入方法接受操作时返回 `true`，客户端返回 `false, "not_master"`，解绑或实体失效后返回 `false, "inactive"`。解绑后读取旧状态会报错。取消订阅和解绑可重复调用。脏事件由游戏调度，同一帧的多次修改可能合并，`previous` 是上次读取到的值。需要计数时同步累计值，不能依赖每次写入都触发一个回调。

### 实体引用的生命周期

`entity` 字段要求目标先取得引擎网络标识。单独调用 `CreateEntity` 与 `AddNetwork` 不保证引用可以解析。当目标的 `Network:GetNetworkID()` 为 −1 时，主模拟端会在写入前报错，避免悄悄丢失引用。优先传入已生成的联网预制件。目标尚未同步、离开可见范围或已销毁时，读取端需要处理 nil。实体引用不应放进持久化快照。

## 验证

运行 `lua5.1 tests/run.lua network` 和 `lua5.4 tests/run.lua network`。测试使用两套独立的模拟引擎，覆盖声明布局、拒写、默认值、订阅释放、重复挂载与类型边界。

原生接口参考本机 DST 的 `scripts/netvars.lua`、`scripts/entityscript.lua`、`scripts/prefabs/player_common.lua`、`scripts/modutil.lua` 和 `scripts/prefabs/player_classified.lua`。模拟测试不能证明网络包在真实游戏中的到达时序。建议用专服和单客户端观察训练场的晶柱生命、护盾和玩家蓄力，分别测试迟加入、离开视野再回来、移除、重连与重启后的值。

在 DST 768999 本地离线专服上实际创建了表中全部 16 种变量。回读检测中，字节数组第二项为 255，浮点数为 1.25，写入 `yellowgem` 读出哈希 423699515，已生成的玩家引用可解析。临时实体的网络标识实测为 −1，初次测试时对自身的引用未能回读，已为此加入写入保护和回归测试。此轮验证仅覆盖专服本地操作。
