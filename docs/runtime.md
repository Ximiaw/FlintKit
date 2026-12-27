# 组件、背包、事件与属性

[回到首页](../README.md) · [双写法速查](api.md) · [烽火驿站的完整例子](../examples/beacon/scripts/fk_beacon/runtime.lua) · [回归测试](../tests/runtime.lua)

这四个模块都能独立安装。下文的声明片段放在同一个 `modmain.lua` 的 `app:finish()` 之前。运行期调用应放在已注册的实体、动作或服务端消息回调中。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.gameplay")(app, { "attribute", "inventory", "event", "component" })
-- 在这里声明
app:finish()
```

[烽火驿站](../examples/beacon/modmain.lua)把它们用于同一次交易。主模拟端验证距离、树枝和背包容量，交付燧石后发出事件。账本组件收到事件就增加成交次数，每笔加 1 声望，每 5 笔额外加 2，最高 100。读档只需恢复成交次数，两个加成和信任标签都能重新计算。使用 `api_style` 切换配置表和链式入口，二者共享同一份存档。

## Component · 自定义组件和副本

组件名与 `scripts/components/` 下的文件名一致。给模组自己的组件加独有前缀。以下示例给篝火挂一个仅在主模拟端存在的计数器。

```lua
app:component():new()
    :set_id("garden_counter")
    :add_prefab("campfire")
    :set_replica(false)
    :set_init(function(counter, inst) counter.count = 0 end)
    :finish()
```

在 `scripts/components/garden_counter.lua` 创建一个可由 DST 调用的类表。也可使用原生的 Class。`component.class` 只提供 `inst`、构造函数和方法查找。

```lua
local Counter = require("mdst.component").class(function(self, inst)
    self.count = 0
end)

function Counter:OnSave()
    return { count = self.count }
end

function Counter:OnLoad(data)
    if data and type(data.count) == "number" then self.count = data.count end
end

return Counter
```

| 字段或调用 | 行为 |
| --- | --- |
| `id`、`prefabs` | 必填组件 ID。可选的预制件 ID 数组会注册 `AddPrefabPostInit`，主模拟端自动挂载。省略数组则手动挂载 |
| `replica` | 设为 true 时在两端调用 `AddReplicableComponent`。还需提供 `scripts/components/<id>_replica.lua` |
| `init(comp, inst)` | 挂载一次执行一次，适合连接属性和监听。重复挂载返回同一个组件 |
| `cleanup(comp, inst, reason)` | `detach` 主动解绑，`component` 原生 RemoveComponent，`entity` 所属实体移除。部分初始化失败也会清理，回调要能处理空字段 |
| `kit.component:attach(inst, id)` | 优先复用已有组件，否则调用 `inst:AddComponent`。客户端或无效实体返回 nil 和原因 |
| `kit.component:find(inst, id)` | 查找本应用已挂载的组件，未挂载返回 nil |
| `kit.component:detach(inst, id)` | 清理本应用的挂接。仅对本应用创建的组件调用 `RemoveComponent`，原有组件继续保留。重复操作返回 false |
| `kit.component:replica(inst, id)` | 读取 DST 的 `inst.replica[id]`。未启用副本、未完成复制或副本不可见时得到 nil |

组件类与副本类由游戏在需要时加载，文件缺失只能在加载时发现。副本不会自动同步任意 Lua 字段，客户端要读已同步的标签、[网络字段](network.md)或原生副本。新增网络字段要在公共初始化的 `SetPristine` **之前**挂载。自动预制件后处理适合普通组件。注册副本后，建议生成时就挂组件，已生成的实体后加副本还需预先安排原生预复制。组件适配器保留原有 `OnRemoveFromEntity`，后续包装也要保留这一调用链。

对照驿站的[服务端账本](../examples/beacon/scripts/components/fk_beacon_ledger.lua)和[只读副本](../examples/beacon/scripts/components/fk_beacon_ledger_replica.lua)。后者通过 `IsTrusted()` 观察声望达到 7 时设置的标签。

## Inventory · 真实物品交换

```lua
app:add("inventory", {
    id = "garden_flint",
    costs = { twigs = 1 },
    rewards = { flint = 1 },
    guard = function(player, station)
        return station and station:IsValid() and station:HasTag("garden_station")
            and not player:HasTag("playerghost") and player:GetDistanceSqToInst(station) <= 16
    end,
    on_success = function(player, station)
        station:PushEvent("garden_trade", { buyer = player })
    end,
})
```

`costs` 和 `rewards` 按预制件 ID 指定正整数数量，可仅写其中一边。两者不能有相同 ID。单笔发放上限为 256 件，防止一次调用生成过多实体。奖励必须是生成时数量为 1 的可入包物品。交易表由服务端声明，请勿用客户端传入的任意物品名和数量直接调用发放方法。

| `kit.inventory` 方法 | 行为 |
| --- | --- |
| `:count(player, name)` | 返回持有数量，不可操作时返回 nil 和原因 |
| `:has(player, name, n)` | 返回是否足量和持有数量。`n` 默认 1 |
| `:can_pay(player, id)` | 只检查已声明的全部材料，不会调用守卫或生成奖励 |
| `:exchange(player, id, station)` | 可选的第三个参数原样传给 `guard` 和 `on_success`。后者在成交后触发 |
| `:consume(player, name, n)`、`:give(player, name, n)` | 服务端直接扣除或发放，默认 1。须先注册至少一条背包声明，发放需要 `SpawnPrefab` |

背包范围沿用 DST 的 `Has` 和 `ConsumeByName`，包括普通物品格、鼠标持有物与关联背包。按预制件名匹配，忽略皮肤。不会消费旁边已打开的箱子。发放用 `CanAcceptCount` 和 `GiveItem`，会考虑合堆。为避免先扣款再因背包满而丢失材料，**交付时就要有空间**，不能依赖随后扣款腾出的格子。

- 写入成功返回 true。失败返回 `false, 原因, 相关物品名`，物品名可能为空。常见原因为 `missing` 缺材料、`full` 无空间、`denied` 守卫拒绝、`busy` 同一玩家重入。守卫也可返回自定义原因。
- `client`、`invalid`、`inventory` 分别表示客户端、实体失效和缺少背包组件。`spawn`、`item`、`stack`、`delivery` 分别表示生成失败、不可入包、初始堆数异常和引擎拒收。`changed` 表示扣款时数量意外变化。
- 按 ID 顺序逐件交付，交付失败会反向移除临时物品、尝试还原已合并的堆数。再次核对材料后才逐项扣款。`on_success` 抛错时已成交，勿直接重试。
- 游戏会在拾取和消耗过程中同步调用其他模组。若其他回调同时更改堆数、转移物品、打断多项扣款，框架无法保证完全回滚，也无法恢复堆叠引起的保鲜度等变化。珍贵的带状态物品、特殊拾取效果和自定义容器需要单独设计交易逻辑。

### 分批发奖与补领

在主模拟端为每名角色的每种奖励来源保留一份账本。先注册至少一条背包声明，再调用 `kit.inventory:ledger(player, allowed)`，`allowed` 是可发物品 ID 数组。角色初始化时创建一次。以下示例使用单独的胜场计数，两个相同物品占两个独立位置。

```lua
local book = assert(kit.inventory:ledger(player, { "goldnugget", "flint" }))
player.garden.rewards = book

-- 由服务端通关事件调用，序号取该玩家此玩法的累计胜场。
local function award(wins)
    local accepted, why = book:enqueue(wins, { "goldnugget", "flint", "flint" })
    if not accepted then return false, why end
    return book:retry()
end
```

| 操作 | 约定 |
| --- | --- |
| `:enqueue(id, items)` | 从 1 开始连续递增，只登记，不发物品。重放或跳号返回 `false, "sequence"`。每批 1 至 256 件，只接受白名单中的预制件 |
| `:status(id)`、`:pending_count()` | 返回 `unknown`、`pending` 或 `paid`，以及全账本尚未发放的物品总件数 |
| `:retry()` | 按顺序逐件调用背包事务。全部成功返回 true。背包满或拒收时停在当前件，返回 false 和原因。异常返回 `false, "error", 原异常`。每次最多发 256 件，仍有余项返回 `false, "limit"`。交付期间拒绝重入 |
| `:save()`、`:load(data)` | 保存最高已登记序号及未完成批次和进度。只向新账本恢复，已使用返回 `false, "already_started"`。支持[组合读档](persistence.md#组合读档) |

胜场和账本应在同一槽保存、校验。重试只调用 `retry`，不再登记胜场或重放整队奖励。角色级序号跨队长、重连与迁移连续，不能拿队长的局部 `run.serial` 代替。见[结算](../examples/vigil/scripts/fk_vigil/battle.lua)与[存档和补领](../examples/vigil/scripts/fk_vigil/players.lua)。

每件确认交付后才推进进度。若其他模组先产生无法回滚的副作用再抛错，或进程在交付和存档之间崩溃，账本无法保证外部副作用只发生一次。

## Event · 分组管理监听与任务

```lua
app:event():new():set_id("garden_watch"):set_side("master")
    :add_listener({
        event = "garden_trade",
        fn = function(station, data)
            station.components.garden_counter.count = station.components.garden_counter.count + 1
        end,
    })
    :add_timer({
        delay = 2, interval = 5, count = 3,
        fn = function(inst, n) inst:PushEvent("garden_pulse", { index = n }) end,
    })
    :finish()
```

`kit.event:attach(inst, id)` 启动一组监听和任务，重复挂载复用同一组。`side` 可选 `master`（默认）、`client`（非主模拟端）、`both`。端不匹配时返回 `nil, "side"`。`kit.event:find(inst, id)` 只查找。

- `listeners` 的每项需要事件名 `event` 和 `fn(owner, data, source, group)`。默认监听自身，可用 `source(owner)` 返回外部实体。可选 `guard` 使用相同参数。`once = true` 只在首次通过守卫时触发，调用业务函数前先注销，支持回调内再次发出同名事件。
- `timers` 的每项需要 `fn(owner, n, group)`，`n` 从 1 递增。只给 `delay` 表示执行一次，允许为 0。`interval` 为正时按秒循环，首次等待默认等于间隔。可给正整数 `count` 限制次数。
- 空声明适合按需添加。`group:listen(spec)` 和 `group:timer(spec)` 返回可重复调用的取消函数。`group:emit(name, data)` 在所属实体上发出普通本地事件。`onremove` 保留给生命周期清理。
- 外部来源移除时对应监听注销。所属实体移除或 `group:detach()` 时取消全部监听和任务。实体尚存可重新挂载。定时器不自动跨存档恢复。

## Attribute · 多来源加成

```lua
app:add("attribute", {
    id = "garden_power", base = 10, min = 0, max = 100,
    on_change = function(inst, current, previous, value)
        inst:PushEvent("garden_power_changed", { current = current, previous = previous })
    end,
})
```

在主模拟端调用 `local power = kit.attribute:attach(player, "garden_power")`。同一实体可挂多项属性，同一个 ID 复用已有值。`kit.attribute:find(player, id)` 只查找。

```lua
power:set("equipment.sword", { add = 4 })
power:set("buff.focus", { mult = 1.5 })
assert(power:get() == 21)
power:remove("equipment.sword")
assert(power:get() == 15)
```

`base` 必填。按来源字符串排序，先把所有 `add` 加到基础值，再乘所有 `mult`，最后按可选的 `min` 和 `max` 截断。允许负加成和零倍率，拒绝负倍率、非有限值和溢出。来源至少提供一种加成，重复设置同名来源会覆盖其整条记录。

`set_base(n)` 改基础值，`clear()` 清空所有来源，`get()` 读结果。成功更新返回 true 和新值。仅在最终值变化时执行 `on_change`，初始化不触发，同一属性在回调内拒绝重入。`save()` 返回独立的 `{ base, mods }` 快照，`load(snapshot)` 完整验证后替换。也可只保存业务数据并在读档时重新计算，避免同时恢复旧装备加成与新装备加成。实体移除或显式 `detach()` 后停止使用旧控制器。

## 验证边界

运行 `lua5.1 tests/run.lua runtime dual` 及 Lua 5.4 同名测试。接口依据为本机 DST 的 `scripts/entityscript.lua`、`entityreplica.lua`、`scheduler.lua`、`components/inventory.lua` 与 `components/stackable.lua`。离线用例覆盖退回已合并物品、守卫与重入、组件清理、外部监听、定时器上限和驿站存档重建。特殊背包、拾取回调、迟加入时的标签可见性需要再进目标游戏环境确认。
