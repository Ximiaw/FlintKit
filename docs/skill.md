# 主动技能与被动技能

[返回首页](../README.md) · [增益与减益](buff.md) · [跨端消息](modules.md#跨端消息) · [训练场示例](../examples/training/scripts/fk_training/player.lua)

`mdst.skill` 负责释放判定、三维资源消耗、启用状态、冷却和被动事件。技能效果由模组提供，可调用增益、战斗和其他模块。所有释放都在主模拟端执行。

## 用饥饿换生命

示例注册主动技能和监听受击的被动技能。主动技能由模组其他服务端代码调用 `skills:attach(player):cast("garden_heal")`。被动技能受击后自动尝试释放。

```lua
local app = require("mdst").new(env)
local skills = require("mdst.skill").adapter()
app:use("skill", skills, 25)
app:add("skill", {
    id = "garden_heal", cooldown = 6, cost = { hunger = 5 },
    can_cast = function(inst)
        return inst.components.health:GetPercent() < 1, "full_health"
    end,
    cast = function(inst)
        inst.components.health:DoDelta(10)
    end,
})
app:add("skill", {
    id = "garden_focus", event = "attacked", cooldown = 12,
    can_cast = function(inst, data)
        return inst.components.sanity ~= nil and data and data.attacker ~= nil
    end,
    cast = function(inst)
        inst.components.sanity:DoDelta(2)
    end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(inst) skills:attach(inst) end,
})
app:finish()
```

如果使用 `require("mdst.foundations")(app)` 安装整套模块，直接取返回表的 `skill` 字段即可。

## 声明

| 字段 | 含义 |
| --- | --- |
| `id` | 必填。应用内唯一的小写标识符 |
| `cast(inst, data)` | 必填。费用已扣、冷却已开始时执行。返回值不参与判定 |
| `can_cast(inst, data)` | 可选纯判定。返回真值放行，或返回 `false, reason` 拒绝。预览和正式释放都会执行 |
| `event` | 省略表示主动。填实体事件名时改为被动，自动接收对应事件参数。不能使用 `onremove` |
| `cooldown` | 冷却的游戏秒数，非负数，默认 0 |
| `cost` | 可选非负费用表。支持 `health`、`hunger`、`sanity`，省略或 0 不消耗 |
| `enabled` | 新实体是否能用，默认 true。可用来实现后续解锁 |
| `persist` | 是否保存冷却和启用状态，默认 true |

主动技能的 `data` 来自调用者，被动技能的 `data` 来自事件。同一事件可以注册多个被动技能。被动技能只能由对应事件触发。冷却按实体和技能分别计算，无周期任务。

## 控制器

至少注册一个技能后，调用 `skills:attach(inst)` 取得控制器。重复调用复用已有监听。客户端返回 `nil, "client"`，失效实体返回 `nil, "invalid"`。

| 方法 | 行为 |
| --- | --- |
| `ctl:can_cast(id, data)` | 预览主动技能能否释放，不扣费、不进入冷却。调用后游戏状态仍可能变化 |
| `ctl:cast(id, data)` | 重新判定并释放主动技能，返回 true 或 `false, reason` |
| `ctl:remaining(id)` | 剩余冷却秒数，无冷却时为 0 |
| `ctl:reset(id)` | 清除指定技能冷却，不能在该技能执行中重置 |
| `ctl:set_enabled(id, enabled)` | 启用或禁用技能，不改变已有冷却 |
| `ctl:save()`、`ctl:load(data)` | 保存和替换启用状态及剩余冷却。空表恢复声明默认值 |
| `ctl:detach()` | 注销全部事件并清理运行状态。实体移除时自动调用 |

内置拒绝原因包括未知技能 `unknown`、尝试手动释放被动 `passive`、禁用 `disabled`、死亡或传送等 `inactive`、冷却 `cooldown`、重入 `busy`、条件不满足 `denied` 或缺少的资源名。自定义条件可返回更具体的拒绝原因。

## 消耗与联机边界

1. 首先检查释放方式、启用状态、实体存活、冷却和自定义条件。传送中、已死亡或玩家幽灵无法释放。
2. 统一预检全部费用。生命必须严格大于消耗值，无敌时不扣生命。缺少组件、资源不足或出现已知的重定向都会拒绝。
3. 依次调用生命、饥饿、理智组件的 `DoDelta`。扣费期间本控制器不会响应由扣费产生的被动。每次扣费后核对余额。其他模组若在组件回调中改变余额或截断费用，会终止释放，已发生的组件事件和扣费无法自动回滚。
4. 开始冷却并执行 `cast`。允许技能命中触发其他被动，同一技能递归调用会拒绝。效果回调抛出的错误会向上传递，费用和冷却仍保留。

客户端仅发出意图。服务端 RPC 应验证玩家身份、参数类型、权限与频率。目标存活、可达性、距离、阵营及消耗以服务端为准。不要将客户端传入的任意技能名和目标直接转交给 `cast`。客户端显示可使用网络字段，技能控制器不自动复制给客机。

持久化槽的保存回调可返回 `ctl:save()`，加载时调用 `ctl:load(data)`。离线时间不会消耗冷却。读档忽略未知技能，剩余冷却最多恢复到当前配置的上限。不会重播技能效果。参考[训练场的共鸣与蓄力](../examples/training/scripts/fk_training/player.lua)。

接口依据为 DST 的 `scripts/entityscript.lua` 及 `scripts/components/health.lua`、`hunger.lua`、`sanity.lua`。运行 `lua5.1 tests/run.lua skill` 验证模拟场景。联机测试需核对快速重复请求、资源不足、断线重连、死亡复活及服务端与客户端的表现。
