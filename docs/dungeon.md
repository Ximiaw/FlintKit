# Dungeon · 挑战区与房间进度

[模块源码](../scripts/mdst/dungeon.lua) · [个人遗迹示例](../examples/expedition/scripts/fk_expedition/ruins.lua) · [守卫 AI](ai.md) · [持久化](persistence.md)

每个控制器管理一名拥有者、一个圆形挑战区和一串按顺序进入的房间。房间是同一位置上的不同挑战阶段，可分别生成临时实体、限时并验证通关条件。地形、地图分片、队伍和传送由模组按需要另行处理。星火远征的挑战区复用现有地表。新世界中的星林由独立的 [WorldGen](worldgen.md) 模块生成。

## 接入

下面的第一室验证钥匙标记，第二室等待机关开启。实际游戏应由可信的服务端事件调用 `run:trigger`。不要让客户端自行提交成功标记或指定奖励。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.adventure")(app, { "dungeon" })
app:add("dungeon", {
    id = "vault", radius = 12, repeatable = false,
    rooms = {
        {
            id = "lock", trigger = "unlock", limit = 30,
            accept = function(player)
                return player:HasTag("garden_key")
            end,
        },
        {
            id = "gate", limit = 45,
            accept = function(player, run, lever)
                return lever and lever:IsValid() and lever.prefab == "garden_lever"
                    and run:contains(lever) and lever.opened_by == player
            end,
        },
    },
    reward = function(player) player:PushEvent("garden_cleared") end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(player)
        local run = kit.dungeon:attach(player, "vault")
        player:ListenForEvent("garden_enter", function() run:enter() end)
        player:ListenForEvent("garden_key_used", function() run:trigger("unlock") end)
        player:ListenForEvent("garden_lever_used", function(_, lever) run:trigger("gate", lever) end)
        player:ListenForEvent("garden_leave", function() run:leave() end)
    end,
})
app:finish()
```

单独安装时可用 `local dungeons = require("mdst.dungeon").adapter()` 和 `app:use("dungeon", dungeons, 28)`。每个应用独立创建适配器。预检检查 `GetTime`、定义重名、房间顺序与 ID、时限、回调及参数类型。

## 声明字段

| 字段 | 说明 |
| --- | --- |
| `id`、`rooms` | 定义 ID 和非空房间数组。房间 ID 在同一定义内唯一 |
| `radius` | 以开局时拥有者的地面坐标为圆心，默认半径 16，边界包含在内 |
| `repeatable` | 默认关闭。启用后每次通关可以开始下一局，每局至多调用一次奖励 |
| `can_enter(owner, run, resume)` | 进入或继续前判定，可检查地形、钥匙、先决任务等。返回假值时保留原状态 |
| `on_fail(owner, run, reason)` | 失败清理完成后调用。主动离开的原因是 `left` |
| `reward(owner, run)` | 最后一室完成并清理后调用。调用前状态已设为 `won`，回调中递归开局或再领奖会被拒绝 |

每个房间声明必填 `id` 和正数 `limit`（模拟秒）。可选 `trigger` 默认为该房间 ID。以下回调都是可选的。

| 房间回调 | 触发时机 |
| --- | --- |
| `enter(owner, run, resume)` | 首次进入、换室或读档继续时初始化临时对象。明确返回 false 则清理并以 `blocked` 失败 |
| `tick(owner, run)` | 约每 0.25 秒检查一次。明确返回 false 则以 `lost` 失败，例如守卫意外消失 |
| `accept(owner, run, payload)` | 事件名匹配后验证额外条件。返回假值只拒绝该次触发，当前房间继续 |
| `exit(owner, run, reason)` | 清场前解除额外监听、恢复临时修改。正常过关原因为 `cleared`，实体移除为 `removed` |

## 生命周期与清理

- `kit.dungeon:attach(owner, id)` 只在主模拟端创建控制器。客户端返回 `nil, "client"`。同一个适配器在同一拥有者上重复绑定同一个 ID 会返回现有控制器。
- `run:enter()` 从 `idle` 或 `failed` 进入第一室，从 `paused` 继续原房间。活动期间重复进入会返回 `false, "active"`。每次新开局递增 `run.serial`，成功局数记录在 `run.wins`。
- `run:contains(target)` 检查是否仍在区域内。`run.x`、`run.z` 是开局中心，`run.index` 从 1 开始，`run:remaining()` 返回剩余秒数。超时、死亡、越界分别以 `timeout`、`dead`、`outside` 结束。即便周期检查尚未运行，主动触发也会复核期限和边界。
- `run:track(inst)` 只传本房间刚生成的临时实体。实体会设为不持久化，并在房间结束时移除。禁止传入玩家、拥有者或已有的世界物件。控制器不能判断任意非玩家对象的所有权。
- `run:trigger(name, payload, ticket)` 触发通关检查，成功自动换室。最后一室成功返回 `true, "won"`。延迟任务应在创建时保存 `local ticket = run.ticket`，回调时传回该值。旧房间的令牌会被拒绝。令牌仅在服务端内存中使用。
- `run:leave()` 主动退出，`run:fail(reason)` 主动判负。失败后可再次进入第一室。回调中禁止重入，若 `tick` 需要判负请返回 false。`run:detach()` 解除全部控制器监听并清理当前房间，拥有者移除时自动执行。

### 场次、失败通知和清场错误

`run` 可能被下一局复用。给队员绑定参战资格时，在第一室 `enter` 保存 `run.session`。每次施法都检查 `run:is_current(saved_session)`、本场名单、存活状态和范围。换室保留场次，每个房间的 `run.ticket` 会更换。重开、读档后继续均生成新场次，两个标识都只在服务端内存使用。实际判断见[蛾灯守夜人](../examples/vigil/scripts/fk_vigil/battle.lua)。

- 清场先撤销房间令牌，再尝试取消计时器、执行 `exit`、逐个移除临时实体，最后清空临时表。某个实体拒绝移除时，其余实体仍会得到清理机会。引擎本身移除失败的实体需要另行排查。
- 活动房间的 `enter`、`tick`、`accept`、`exit` 或清场抛错后，状态变为 `failed`，`on_fail` 收到一次 `error`。多个回调同时抛错时，优先重新抛出最初的错误。活动中或暂停时移除控制器也通知一次 `removed`。在 `on_fail` 解除灯塔、队员等外部引用，避免在 `exit` 重复结算。
- `can_enter` 尚未进入活动房间，拒绝或抛错仍由调用方撤销占位。最后一室清场完成后才记胜。`reward` 抛错保留胜场，不会转为失败或再次调用。建议先释放整队，再按成员登记[待发物品](runtime.md#分批发奖与补领)。

## 存读档

`run.data` 存放当前房间的普通表、字符串、有限数值和布尔值。表键可为字符串或正整数。临时实体、函数和任务放入 `run.runtime`。两张表在换室时重建，只有 `data` 进入快照。

`run:save()` 保存挑战 ID、局号、胜场、状态、房间序号、开局中心、剩余时间和房间数据副本。`run:load(snapshot)` 要求控制器尚未开始挑战。先校验再应用，已开局的控制器拒绝覆盖。活动中的快照恢复为 `paused`，不在玩家位置尚未就绪时生成临时实体。再次调用 `enter` 才会校验原中心并重建房间。离线时间不计入限时。恢复已通关记录不会再次发奖励。

奖励回调应尽量简短。控制器阻止本局重复结算，不提供外部账本的事务或崩溃回滚。房间顺序、时限、奖励规则发生变化时，在持久化模块中迁移旧快照。

## 星火远征的实例

地表开阔处点击进入，守卫从挑战中心约 4 个单位外出现。第一室为 80 血的骑士，第二室为 120 血的主教，每室限时 45 秒。每次攻击基础伤害 32，加上装备和职业提供的力量。两次攻击至少相隔 0.6 秒。守卫仅关注自己的挑战者，金色防御期间减免 65% 伤害，不会攻击路人或破坏建筑。离开中心 12 个单位、超时、死亡或主动退出都会清场。全部通过后向拥有者发出一次 `fk_cleared` 事件。读档继续时保留守卫剩余血量，临时防御循环重新开始。

接口参考本机 DST 的 `scripts/entityscript.lua`、`components/health.lua`、`prefabs/knight.lua`、`prefabs/bishop.lua`、`stategraphs/SGknight.lua` 和 `stategraphs/SGbishop.lua`。运行 `lua5.1 tests/run.lua ai dungeon` 可检查两名模拟玩家的独立挑战、错序事件、重试、存档、冷却、清理和奖励。画面与网络显示还应分别在主机和远端客户端核对。
