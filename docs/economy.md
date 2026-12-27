# Economy · 游戏币与个人商店

[返回首页](../README.md) · [任务奖励](quest.md) · [存档与迁移](persistence.md) · [星火远征示例](../examples/expedition/scripts/fk_expedition/town.lua)

每个商店与一个游戏实体绑定，独立管理游戏币、虚拟物品数量和可售库存。商品、价格、限量和补货间隔由模组在服务器预先声明。虚拟材料保存在账本中，不在玩家背包里生成实体。

也可以用 `local markets = require("mdst.adventure")(app, { "economy" }).economy` 代替下方适配器创建与 `app:use` 两行。

## 个人商店示例

```lua
local app = require("mdst").new(env)
local markets = require("mdst.economy").adapter()
app:use("economy", markets, 27)
app:add("economy", {
    id = "garden_market", coins = 60, refresh = 90,
    goods = {
        { id = "stardust", buy = 5, sell = 2, stock = 12 },
        { id = "leaf", buy = 1, initial = 3 },
    },
    can_trade = function(player)
        return not player:HasTag("busy"), "busy"
    end,
    on_trade = function(player, receipt)
        player:PushEvent("garden_trade", receipt)
    end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(player) player.market = markets:attach(player, "garden_market") end,
})
app:finish()
```

在服务端取得 `local shop = player.market` 后，对新建的商店执行 `shop:buy("stardust", 2, 1)`，成功时扣 10 币、个人星砂加 2、可售库存减 2。再执行 `shop:sell("stardust", 1, 2)`，获得 2 币并交回一颗星砂。此时玩家有 52 币与一颗星砂，商店可售 11 颗。

## 交易约束

- `coins` 是初始余额，默认 0。`goods` 是非空商品数组，每项的 `id` 在该商店内唯一。`initial` 表示玩家起始持有数，默认 0。
- `buy` 是玩家的购买单价，正整数。`sell` 是卖给商店的单价，省略表示不可卖出，给出时为不超过购买单价的正整数。
- `stock` 是可售件数上限，也是开店时的库存。省略时不限量。卖出会补回有限库存，最多到上限。超出容量的商品仍按原价回收。个人持有数与商店库存分别计算。
- `refresh` 为至少 1 秒的模拟时间，省略时不自动补货。读取库存、保存或交易时按需检查时钟。跨过一个或多个周期后，所有有限库存恢复到上限，并保留所在周期已经过的时间。没有每个玩家独立轮询的任务。
- 余额、数量、单价、交易总额和请求号的上限均为 2147483647。先检查数量和总价，再检查库存、持有数、余额与上限。非整数、非有限数、非正数量、溢出以及未知商品会被拒绝。

## 接口

`markets:attach(inst, id)` 只在主模拟端挂载。重复调用返回同一对象。客户端返回 `nil, "client"`，失效实体返回 `nil, "invalid"`。死亡、幽灵和离场状态禁止交易或修改资产。

| 方法 | 返回值 |
| --- | --- |
| `shop:balance()`、`shop:count(id)` | 币余额、该材料持有量 |
| `shop:stock(id)`、`shop:price(id)` | 可售库存，或购买和卖出的两种单价。无限库存返回 `math.huge`，未知商品返回 nil |
| `shop:next_request()` | 下一笔交易所需的序号，初始为 1 |
| `shop:buy(id, n, request)`、`shop:sell(id, n, request)` | 成功返回 `true, receipt`，失败返回 `false, reason` |
| `shop:credit(n)`、`shop:debit(n)` | 服务端为奖励等逻辑增加或扣除游戏币 |
| `shop:give(id, n)`、`shop:spend(id, n)` | 服务端授予或消耗虚拟物品，不改变商店库存。与游戏币调整一样，返回 `true, 新数量` 或 `false, reason` |
| `shop:save()`、`shop:load(data)` | 独立快照和整份恢复。只用于可信的服务端存档 |
| `shop:detach()` | 解除绑定，旧对象不再接受交易。实体移除时自动解绑 |

`can_trade(inst, action, id, amount, total)` 可选。返回真值放行，或返回 `false, reason` 拒绝。只做条件判断。可选 `on_trade(inst, receipt)` 在成交后执行，回执包含 `action`（`buy` 或 `sell`）、`id`、`amount`、`total`、`request`、`balance`、`count`。回调中的同一商店重入会被拒绝。通知出错时已完成的交易保留，不自动回滚。

## 联机与存档

1. RPC 从游戏提供的玩家实体获取其商店，核对操作权限、交互条件及调用频率。只接受允许的动作、商品、数量和请求号。禁止客户端提交价格、余额、任意玩家对象或存档。
2. 买卖共用递增请求号。只接受与 `next_request()` 相等的正整数，旧号和跳号返回 `sequence`。合法交易请求即使因库存、余额、条件或持有数不足被拒绝，仍会消耗该号，避免稍后重放成交。格式错误、未知商品、禁止卖出、总价溢出或尚未进入交易检查时不消耗请求号。
3. 将当前期望的请求号发给客户端，重试同一请求时沿用原号。重连或请求失败时以服务端为准重新同步。服务端本地操作可以直接取 `next_request()`。如果每次收到 RPC 都重新生成编号，商店无法区分重复消息和两次独立操作，此时需在 RPC 层另行去重。
4. `save()` 记录 `coins`、`items`、`stock`、`sequence`，启用刷新时另存 `remaining`。离线期间刷新倒计时暂停。加载时先校验数值和上限，再替换整份状态。增加商品或缩短刷新周期时，使用 [Persistence](persistence.md) 补齐或调整旧记录。余额和持有数不会自动与其他分片或其他玩家共享。

常见拒绝原因有 `sequence`、`amount`、`unknown`、`not_for_sale`、`overflow`、`coins`、`stock`、`items`、`busy`、`inactive` 和 `denied`。达到请求号上限后不再接受新交易，需通过存档迁移和新的会话编号方案重新开始计数。

## 验证

原生接口参考本地 DST 的 `GetTime` 和 `scripts/entityscript.lua` 中的实体移除事件。运行 `lua5.1 tests/run.lua economy quest` 或 `lua5.4 tests/run.lua economy quest`。实机可用独立测试角色买空库存，重连后核对余额、持有数与补货时间，随后尝试重复卖出和余额不足的购买。
