# 动作、状态图与特效

[双写法示例](../examples/beacon/scripts/fk_beacon/interaction.lua) · [方法表](api.md) · [两端初始化](prefabs.md) · [验证用例](../tests/interaction.lua)

在 `modmain.lua` 安装所需模块。`action` 负责玩家操作，`stategraph` 把操作、事件和时间线挂接到游戏状态图，`effects` 在指定端生成特效。它们分别按优先级 25、26、24 注册。三者可以独立使用，`action` 即使单独安装也能使用默认的玩家状态图。

## 右键交互

让玩家在地面上的燧石旁右键「扬尘」。客户端和主模拟端都注册这个动作。玩家走到目标附近后，主模拟端再次检查目标，再生成特效。`small_puff` 由游戏提供。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.gameplay")(app, { "action", "effects" })

app:add("effects", { id = "garden_dust", prefab = "small_puff" })
app:add("action", {
    id = "garden_wave", label = "扬尘", component = "inspectable",
    priority = 3, distance = 2, range = 4,
    available = function(_, source) return source.prefab == "flint" end,
    perform = function(act)
        return kit.effects:play("garden_dust", act.target) ~= nil
    end,
})
app:finish()
```

同一示例可以改写为链式调用。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.gameplay")(app, { "action", "effects" })

app:effects():new():set_id("garden_dust"):set_prefab("small_puff"):finish()
app:action():new():set_id("garden_wave"):set_label("扬尘"):set_component("inspectable")
    :set_priority(3):set_distance(2):set_range(4)
    :set_available(function(_, source) return source.prefab == "flint" end)
    :set_perform(function(act)
        return kit.effects:play("garden_dust", act.target) ~= nil
    end):finish()
app:finish()
```

### 动作参数

| 字段 | 说明 |
| --- | --- |
| `id`、`label` | 小写 ID 和显示文本。`garden_wave` 对应 `ACTIONS.GARDEN_WAVE` 和 `STRINGS.ACTIONS.GARDEN_WAVE`。注册完成后可读 `kit.action.definitions.garden_wave` |
| `kind`、`component` | 默认 `SCENE`。组件名必填，使用小写。组件所在实体见下表 |
| `right`、`priority` | 默认右键、优先级 0。显式 `false` 表示左键。背包格使用操作有时省略按键，按右键处理 |
| `invalid_hold_action` | 可选布尔值。设为 true 时阻止原生玩家控制器长按重复执行，适合换档等单次操作。链式调用为 `:set_invalid_hold_action(true)`。服务端仍须自行处理冷却。 |
| `distance`、`range` | `distance` 是原生走近距离，省略时由游戏决定。`range` 是执行时的水平中心距离上限，默认 4。前者不能大于后者。大型建筑需预留碰撞半径 |
| `available(doer, source, target, point)` | 可选。两端收集时和主模拟端执行前都会调用，返回真才允许。只读公开标签或副本，避免扣费、播放特效或访问仅服务端存在的组件 |
| `guard(act)` | 可选。主模拟端在执行前验证权限、资源、地形或冷却等游戏规则，返回假值时取消 |
| `perform(act)` | 必填。主模拟端接收原生 `BufferedAction`，返回成功布尔值及可选的失败原因。资源扣除与业务效果都放在这里 |
| `graphs` | 默认安装 `wilson` 和 `wilson_client` 的 `doshortaction` 处理器。自定义列表时每项提供 `graph`、`state`、可选 `condition`。传空数组可另用 `stategraph.handlers` 接管 |

| kind | source 上需要有 component | target | point |
| --- | --- | --- | --- |
| `SCENE` | 场景实体 | 同 source | 空 |
| `INVENTORY` | 玩家持有的物品 | 空 | 空 |
| `USEITEM` | 玩家使用的物品 | 场景目标或自己持有的物品 | 空 |
| `EQUIPPED` | 玩家穿戴的物品 | 场景目标 | 空 |
| `POINT` | 玩家持有的物品 | 空 | 目标坐标 |

`act.doer` 是动作发起者，`act.target` 是实体目标，`act.invobject` 是使用的物品，`act:GetActionPoint()` 返回目标坐标。内置检查要求存活、有效的非幽灵玩家。物品类动作核对最终所有者，装备动作额外核对穿戴状态和直接持有者。已进背包的目标不按场景坐标判断。地面目标在执行前检查距离，能否跨海、跨墙或在指定位置放置建筑仍须由模组检查。

原生 `AddComponentAction` 在一个模组内对相同类型、相同组件只保留一个收集函数。适配器会把同一应用中的候选合并，按声明顺序追加。避免在另一个应用或原生代码中重复占用同一组。两端的注册清单和顺序必须相同。不同模组请使用各自的 ID 前缀。

## 为动作配接状态图

[烽火驿站](../examples/beacon/scripts/fk_beacon/interaction.lua) 显式传入 `graphs = {}`，再在两张图上指定同一原生短动作。`wilson_client` 播放预测动画，`wilson` 在服务端时间线中执行动作。若改用自定义状态，客户端需要调用 `PerformPreviewBufferedAction`，处理服务器状态匹配、中断和超时。真正的 `PerformBufferedAction` 留在服务端执行。请先检查所需动画在目标角色上是否存在。

下面的示例向 `wilson` 增加一个由事件触发的状态。角色闲置时，从主模拟端调用 `player:PushEvent("garden_signal")` 可播放一次短动作。这个独立事件未绑定任何玩家操作，无需消费缓冲动作。

```lua
local app = require("mdst").new(env)
require("mdst.gameplay")(app, { "stategraph" })

local function stop(inst)
    inst.sg:GoToState("idle")
end

app:add("stategraph", {
    graph = "wilson",
    events = {{
        name = "garden_signal",
        fn = function(inst)
            if inst.sg:HasStateTag("idle") then inst.sg:GoToState("garden_show") end
        end,
    }},
    states = {{
        name = "garden_show", tags = { "busy" },
        onenter = function(inst)
            inst.components.locomotor:Stop()
            inst.AnimState:PlayAnimation("pickup")
            inst.sg:SetTimeout(1)
        end,
        timeline = {{
            frame = 3, fn = function(inst) inst:PushEvent("garden_show_started") end,
        }},
        events = {{ name = "animover", fn = stop }},
        ontimeout = stop,
    }},
})
app:finish()
```

- `graph` 是游戏里的状态图名。`states`、`events`、`handlers` 都是数组，至少提供一项有效内容。链式写法支持 `:add_state(spec)`、`:add_event(spec)`、`:add_handler(spec)`。
- 状态有唯一的 `name`，可选 `tags`、`onenter`、`onexit`、`onupdate`、`ontimeout`、`events` 和 `timeline`。回调遵循原生签名。预测端可指定 `server_states` 及 `forward_server_states`，服务端可指定 `no_predict_fastforward`。
- 时间线条目使用 `{ time = 秒数, fn = 回调 }` 或 `{ frame = 整数帧, fn = 回调 }`，从 0 开始，按 `FRAMES` 换算。同一时刻的多步逻辑请合并为一个回调，避免原生排序不稳定。
- 事件项使用 `{ name = 事件名, fn = 回调 }`，名称按小写去重。状态内的事件先处理，返回真时阻止继续分发到图级事件。
- 动作处理器使用 `{ action = "garden_wave", state = "doshortaction" }`，可引用已有原生动作。`state` 也可以是 `fn(inst, act)`，返回目标状态名或 nil。可选 `condition(inst)` 决定当前是否能进入。每张图的同一动作只允许绑定一次，含 `action.graphs` 的快捷声明。
- 预检能核对当前应用内的重名和对动作 ID 的引用。引擎稍后才构建完整状态图，原生状态名、事件名和其他模组的覆盖关系仍要在游戏内核对。使用 `app:use` 手工安装时，请把 `action` 排在 `stategraph` 前。

## 播放特效

`kit.effects:play(id, target, data)` 成功返回本次生成的实体，失败返回 `nil, reason`。原因有 `unknown`、`side`、`target`、`spawn`。目标可用有效实体或 `{ x = 1, y = 0, z = 2 }`，点坐标可省略 y。附着模式只接受实体。

| 字段 | 说明 |
| --- | --- |
| `id`、`prefab` | 必填小写 ID。选择已有的特效预制件或模组自有特效，生成后统一设为不存档 |
| `side` | 默认 `"master"`。网络特效由主模拟端生成。`"local"` 跳过专服，适合拥有 HUD 的主机或客户端调用，必须使用无网络的本地预制件 |
| `offset`、`follow` | 默认偏移 `{ 0, 0, 0 }`。普通模式为世界坐标偏移，`follow = true` 时设置父实体，并使用相对坐标 |
| `scale`、`duration` | 可选正数。三轴统一缩放，期限以秒计。省略期限时由特效自身清理 |
| `configure(fx, target, data)` | 设定位置后回调，可将 `play` 的第三个参数传给特效。回调只在生成端运行 |
| `sound` | 可选声音事件路径。优先使用特效的 `SoundEmitter`，其次使用目标实体，二者都没有则跳过 |

`small_puff` 等游戏 `fx` 列表中的代理会被引擎回收并重用。框架禁止给这类代理叠加 `duration` 或声明为 `local`。其动画和声音由游戏的本地实体播放。不要长期保存、延时修改或手工移除这些代理。自建特效应在动画结束时主动清理，或设置 `duration`。

## 验证与引擎依据

运行 `lua5.1 tests/run.lua interaction`。在专服和一个客户端中，验证右键提示、自动走近、预测状态、服务端实际执行次数、目标中途消失以及特效出现的位置。不同角色动画、手柄、额外的动作候选和其他模组对状态图的改写需要分别验证。

接口依据为本地 DST 的 `scripts.zip` 中的 `scripts/modutil.lua`、`componentactions.lua`、`components/playeractionpicker.lua`、`components/inventory.lua`、`bufferedaction.lua`、`stategraph.lua`、`stategraphs/SGwilson.lua`、`stategraphs/SGwilson_client.lua`、`fx.lua` 和 `prefabs/fx.lua`。框架只引用接口和预制件名称。
