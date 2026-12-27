# Quest · 任务进度与交付

[返回首页](../README.md) · [商店与游戏币](economy.md) · [个人存档](persistence.md) · [星火远征示例](../examples/expedition/scripts/fk_expedition/town.lua)

`mdst.quest` 管理每个实体的任务状态。相同任务可挂到多名玩家，多条任务可以共享一个玩家事件。目标进度、接取和奖励都由主模拟端处理。

也可以用 `local tasks = require("mdst.adventure")(app, { "quest" }).quest` 代替下方适配器创建与 `app:use` 两行。

## 用事件推进目标

示例要求玩家训练两次、完成一次遗迹挑战。玩家必须先接任务，之前的事件不会计入进度。客户端可以发出接取与交付请求，由服务端验证后分别调用 `player.journal:accept()`、`player.journal:claim()`。

```lua
local app = require("mdst").new(env)
local tasks = require("mdst.quest").adapter()
app:use("quest", tasks, 27)
app:add("quest", {
    id = "garden_trial",
    objectives = {
        { id = "practice", event = "garden_practiced", count = 2 },
        { id = "clear", event = "garden_room_cleared", match = function(_, data)
            return data and data.room == "tower"
        end },
    },
    reward = function(player, round)
        player:PushEvent("garden_reward", { round = round })
    end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(player) player.journal = tasks:attach(player, "garden_trial") end,
})
app:finish()
```

在主模拟端确认真实行为完成后调用 `player:PushEvent("garden_practiced")` 和 `player:PushEvent("garden_room_cleared", { room = "tower" })`。不要把客户端提交的事件名、进度或奖励当成完成证明。示例的 `garden_reward` 事件由模组自行消费，也可以在 `reward` 中调用个人商店的 `credit`。

## 声明与状态

- `id` 在当前应用内唯一。`objectives` 为非空数组，目标按数组顺序处理，每项目标需要唯一的 `id`，`count` 默认 1，范围为 1 至 2147483647 的整数。
- `event` 可省略，此时只通过服务端 `advance` 增加进度。指定事件时不能使用实体清理事件 `onremove`。每次收到匹配事件默认加 1。
- `match(inst, data)` 是可选的事件判定。返回 true 加 1，返回正整数增加对应数量，返回 false 或 nil 忽略。多个目标监听同一事件时，先对全部未完成目标求值，验证通过后一起提交。超出目标的进度截到目标值。
- `can_accept(inst, journal)`、`can_claim(inst, journal)` 是可选的纯判定函数，返回真值放行或 `false, reason` 拒绝。需要任务链时，可在下一条任务的接取条件中检查前一条任务的 `completed()`。
- `reward(inst, round, journal)` 在本轮完成标记写入后调用。把背包空间、货币上限等检查放在 `can_claim` 中。奖励回调的返回值不改变结算。回调抛错会传播，但本轮仍记为已交付，不能自动撤销其他模块已经执行的操作。
- `on_change(inst, action, journal)` 收到 `accept`、`progress`、`ready`、`claim` 或 `abandon`。同一事件命中多个目标时只通知一次。回调期间拒绝同一控制器的重入请求，其他任务仍可独立响应。

| 状态 | 含义 | 操作 |
| --- | --- | --- |
| `open` | 未接取 | `accept()` 通过条件后开始 |
| `active` | 进行中 | 事件或 `advance` 累计目标 |
| `ready` | 所有目标已完成 | `claim()` 检查交付条件并发奖 |
| `done` | 已交付的一次性任务 | 不能重新接取或重复领奖 |

默认只可完成一次。声明 `repeatable = true` 后，交付自动回到 `open`，再次接取才会重新计数。交付次数达到 2147483647 后停止重复。进行中和待交付任务都可以 `abandon()`，本轮进度会清空，不发奖，已交付次数保留。

## 控制器

用 `tasks:attach(inst, id)` 获取控制器。重复挂载同一个任务只安装一份监听。客户端返回 `nil, "client"`，无效实体返回 `nil, "invalid"`。实体移除时自动 `detach()`。手动解绑会丢弃内存中的进度，请先保存。

| 调用 | 结果 |
| --- | --- |
| `journal:state()`、`journal:completed()` | 当前状态和已交付轮数 |
| `journal:progress(id)` | 返回当前值与目标值。未知目标返回 `nil, "unknown"` |
| `journal:advance(id, n)` | 手动增加进度，省略数量时加 1。独立于事件过滤器 |
| `journal:accept()`、`journal:abandon()`、`journal:claim()` | 成功返回 true，拒绝返回 `false, reason` |
| `journal:save()`、`journal:load(data)` | 保存或替换进度，不回放事件与奖励 |

死亡、幽灵、离场、已解绑或非主模拟端不能推进任务。常见拒绝原因包括 `busy`、`inactive`、`unavailable`、`not_active`、`not_ready`、`unknown`、`amount`、`full` 和 `denied`。

快照由 `active`、`completed`、`counts` 组成。读档时验证整份进度，再替换旧状态。未知的目标、超额进度和矛盾状态会抛错。改动目标 ID、数量或重复规则时，先用 [Persistence](persistence.md) 迁移旧数据。只从可信存档恢复，不能将客户端上报的表交给 `load`。

## 验证

引擎接口参考本地 DST 的 `scripts/entityscript.lua` 中的事件分发和解绑机制。运行 `lua5.1 tests/run.lua quest economy` 或 `lua5.4 tests/run.lua quest economy`。实机验证时，依次尝试未接任务通关、接取后通关、待领奖重连、重复交付及换角色，检查每个角色的独立进度。
