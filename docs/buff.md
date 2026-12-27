# 增益与减益

[返回首页](../README.md) · [技能](skill.md) · [训练场示例](../examples/training/scripts/fk_training/player.lua)

`mdst.buff` 让一个实体同时持有多种状态。以状态 ID 区分，每种状态共用一个层数、一份持续时间和一个最近来源。框架在主模拟端负责计时与清理，具体效果由模组的回调设置。玩家、怪物及其他实体都可以附加控制器。

## 受击后加速

下面的 `modmain.lua` 在玩家受击后提供 6 秒加速，最多累计 3 层，每层提升 10%。移除时只撤销本模组的速度修正。

```lua
local app = require("mdst").new(env)
local buffs = require("mdst.buff").adapter()
app:use("buff", buffs, 24)
app:add("buff", {
    id = "garden_dash", duration = 6, max_stacks = 3, remove_on_death = true,
    can_apply = function(inst)
        return not inst:HasTag("playerghost") and not inst.components.health:IsDead()
    end,
    on_change = function(inst, stacks)
        local motor = inst.components.locomotor
        if not motor then return end
        if stacks > 0 then
            motor:SetExternalSpeedMultiplier(inst, "garden_dash", 1 + stacks * .1)
        else
            motor:RemoveExternalSpeedMultiplier(inst, "garden_dash")
        end
    end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(inst)
        local ctl = buffs:attach(inst)
        inst:ListenForEvent("attacked", function(_, data)
            ctl:apply("garden_dash", data and data.attacker)
        end)
    end,
})
app:finish()
```

多模块应用也可用 `local kit = require("mdst.foundations")(app, {"buff", "skill"})` 一次安装，再用 `kit.buff:attach(inst)`。同一个应用只需安装一次。声明先于玩家初始化回调注册。

## 定义与叠加

| 字段 | 含义 |
| --- | --- |
| `id` | 必填。应用内唯一的小写标识符 |
| `kind` | `buff` 或 `debuff`，默认 `buff`。用于分类驱散 |
| `duration` | 持续的游戏秒数，正数。省略时持续至明确移除 |
| `max_stacks` | 层数上限，正整数，默认 1 |
| `policy` | 重复施加的策略，默认 `refresh` |
| `dispellable` | 能否被 `dispel` 批量驱散，默认 true |
| `remove_on_death` | 是否收到实体的 `death` 事件时清除，默认 false |
| `persist` | 是否纳入快照，默认 true |
| `can_apply(inst, source, amount)` | 可选纯判定。返回假值拒绝施加，第二个返回值可指定拒绝原因 |
| `on_change(inst, stacks, old, reason, source)` | 首次施加、刷新、增减层、移除或读档时调用。使用新层数设置效果，0 表示移除 |
| `interval` 与 `on_tick(inst, stacks, source)` | 成对提供。每隔正数秒触发一次。首次施加后等满一个间隔才执行 |

| policy | 层数 | 到期时间 | 下一次周期 |
| --- | --- | --- | --- |
| `refresh` | 累加 | 从当前时间重新计时 | 保留 |
| `extend` | 累加 | 在原期限上增加一个持续时长 | 保留 |
| `keep` | 累加 | 保留 | 保留 |
| `replace` | 使用本次层数 | 重新计时 | 重新计时 |
| `ignore` | 已有时拒绝 | 保留 | 保留 |

满层后仍按策略处理时间。每种状态最多占用一个延时任务。到期和周期同帧时先到期，延迟帧不会补发错过的周期。来源为最近一次成功施加的实体，省略、已移除或读档后为 nil。

## 控制器

`buffs:attach(inst)` 幂等。非主模拟端返回 `nil, "client"`，失效实体返回 `nil, "invalid"`。只有在至少注册一项声明后才能调用。

| 调用 | 行为 |
| --- | --- |
| `ctl:apply(id, source, amount)` | 来源可省略，数量默认 1，需正整数。返回 `true, 层数` 或 `false, 原因`。常见原因有 `unknown`、`inactive`、`active`、`source`、`denied` |
| `ctl:stacks(id)`、`ctl:remaining(id)` | 返回层数、剩余秒数。未持有时均为 0，永久状态剩余时间为 `math.huge` |
| `ctl:remove(id, amount)` | 指定移除层数或省略以清除全部，返回是否移除。可直接移除不可驱散状态 |
| `ctl:dispel(kind)` | 按定义顺序驱散指定分类，省略分类则处理两类。返回移除的状态种数 |
| `ctl:save()`、`ctl:load(data)` | 获取或替换本实体的状态快照 |
| `ctl:detach()` | 解除监听、取消任务并清除效果。实体移除时自动执行 |

`reason` 可为 `apply`、实际使用的叠加策略名、`expire`、`remove`、`dispel`、`death`、`clear`、`load`、`detach`。读档时按定义顺序逐项执行清除和恢复。请勿在 `on_change` 内递归施加相同状态。需要客户端图标或层数时，在变更回调中写入单独的网络字段。

## 存读档与验证

将 `ctl:save()` 的结果写入持久化槽，在读档回调里执行 `ctl:load(data)`。快照按 ID 记录层数、剩余期限及距离下一周期的秒数。离线不消耗时间。不保存来源实体或回调，永久状态省略期限。加载前先验证记录，跳过已删除的 ID 和未持久化状态，按新上限截断层数。传入空表会清除现有状态。参见[训练场玩家存档](../examples/training/scripts/fk_training/player.lua)。

计时与移除顺序参考 DST `scripts/entityscript.lua` 的 `DoTaskInTime`、`ListenForEvent`、`RemoveEventCallback` 及 `scripts/scheduler.lua`。本地运行 `lua5.1 tests/run.lua buff`。联机验证时，在主机触发叠层、死亡、读档和到期，核对客机显示与移动效果能否同步恢复。
