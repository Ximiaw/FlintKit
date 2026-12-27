# 对话与临时小队

[烽火驿站](beacon.md) · [完整双写法](../examples/beacon/scripts/fk_beacon/social.lua) · [回归测试](../tests/social.lua)

## 让玩家选择

下面是一个不依赖 UI 的完整例子。把 `start(player, sign)` 放入服务端动作，在返回的 `view` 中取出选项和修订号。真正接入时，用网络字段把展示内容发给客户端，选择通过 RPC 送回服务器。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.gameplay")(app, { "dialogue", "party" })
app:add("party", { id = "trail", limit = 4 })
app:add("dialogue", {
    id = "sign", start = "ask", range = 4, timeout = 20,
    nodes = {
        ask = { text = "要组队吗？", options = {
            { label = "创建队伍", next = "done", run = function(player)
                return kit.party:get("trail"):create(player)
            end },
            { label = "离开" },
        } },
        done = { text = "队伍已建立。", options = { { label = "告辞" } } },
    },
})
app:finish()
return function(player, sign)
    if kit.dialogue:open("sign", player, sign) then
        return kit.dialogue:view(player)
    end
end, kit
```

链式可写 `app:dialogue():new():set_id("sign"):set_start("ask"):add_node("ask", spec):finish()`，其中 `spec` 是包含 `text` 和 `options` 的节点表。预检会校验入口和所有 `next` 指向。允许从子菜单回到上一层。

| 接口 | 行为 |
| --- | --- |
| `open(id, player, target)` | 每个适配器每名玩家同时只有一个会话。已打开返回 `false, "busy"`。配置 `range` 时必须传目标，按世界距离检查。仅主模拟端可打开和选择 |
| `view(player)` | 返回独立展示快照 `{ id, node, text, options, revision }`。选项是已过滤的文本数组。没有会话返回 nil |
| `choose(player, revision, index)` | 使用**展示数组**从 1 开始的序号。重新核验版本、距离、`guard` 和选项条件。旧版返回 `stale`，重入返回 `busy`，非法序号返回 `invalid`。选项失效或拒绝时刷新并换号 |
| `close(player, reason)` | 取消计时和实体移除监听。玩家或目标移除、超时、无可用选项时也会关闭。每次展示重新开始计时，默认 30 秒 |

- `text` 和 `label` 可为非空文本或返回非空文本的 `fn(player, target)`。`guard(player, target, node)` 控制整个会话。`when(player, target)` 控制单项可见性。条件和文本回调应只读。
- `run(player, target)` 返回显式 false 表示业务拒绝并留在原节点。成功时转到 `next`，省略则结束。异常会关闭会话并上抛。回调中已交付的物品不会自动撤回。
- `on_change(player, view, reason, target)` 在展示、刷新和关闭时调用。关闭时 `view` 为 nil，目标或玩家可能已失效。距离在打开和选择时核验，不会按帧扫描。
- 客户端只回传选项序号和修订号。服务端从引擎获得真实玩家，从会话取得目标。修订号用于淘汰过期操作，权限仍应在服务端重验。会话不跨存档。

## 同分片队伍

`local team = kit.party:get("trail")` 取得一套规则。每套规则允许多个队伍，每个玩家只能在其中一队。`limit` 默认 4，最小 2。`timeout` 是邀请有效秒数，默认 20。可传 `eligible(player)` 限定成员资格。请在主模拟端传入有效游戏实体。

| 调用 | 行为 |
| --- | --- |
| `create(p)`、`invite(p, q)` | 创建队伍或由队长发邀请。满员、已有队伍或已有待处理邀请会拒绝邀请 |
| `inviter(q)`、`accept(q, p)`、`decline(q)` | 查询邀请人、接受指定队长的邀请或拒绝。接受会复查资格、容量及邀请是否仍有效 |
| `leader(p)`、`members(p)` | 查询队长或取得按加入顺序排列的实体数组副本，队长排第一。无队伍返回 nil 或空表 |
| `transfer(p, q)`、`kick(p, q)` | 队长可与同队成员交换位置或将其他队员移出 |
| `leave(p)`、`disband(p)` | 离开队伍或由队长解散。队长离开后顺位接任。转让、满员、队长离场和解散会取消待处理邀请 |

`on_change(members, reason, actor)` 在变化后收到数组副本，适合刷新状态栏。`reason` 包括 `create`、`invite`、`join`、`leave`、`transfer`、`disband`、`decline`、`cancel`、`expire`。解散时收到原成员列表，退出和踢出均为 `leave`。邀请变化的 `actor` 是受邀者。请避免在通知回调中递归更改队伍。

队伍随在线角色实体存在。断线、换角色或跨分片导致实体移除时自动离队。跨分片匹配、离线名册、分赃和友伤取决于模组规则，框架不会自动改变它们。
