# 装备、词条与套装

[返回首页](../README.md) · [职业成长](profession.md) · [装备物品预制件](prefabs.md) · [星火远征示例](../examples/expedition/scripts/fk_expedition/growth.lua)

`mdst.equipment` 在主模拟端管理穿戴者的装备槽和强化进度。可以直接跟随原版背包的穿戴事件，也可另设一个独立于背包的徽章或远征武器槽。属性以数值表返回，由模组选择哪些数值进入伤害、移速、UI 等系统。

## 穿上套装

下例在玩家拿起长矛或穿上木甲时自动统计套装。长矛的基础加成和锋利词条合计为 4 点力量，配上木甲再增加 3 点。取下任一件即失去套装加成。

```lua
local app = require("mdst").new(env)
local equipment = require("mdst.equipment").adapter()
app:use("equipment", equipment, 27)
app:add("equipment", {
    id = "garden_guard",
    affixes = { sharp = { power = 1 }, steady = { defense = 2 } },
    gems = { amber = { power = 2 } },
    sets = { grove = { [2] = { power = 3 } } },
    items = {
        spear = {
            slot = GLOBAL.EQUIPSLOTS.HANDS, prefab = "spear", set = "grove",
            stats = { power = 3 }, growth = { power = 2 }, max_level = 3,
            affixes = { "sharp", "steady" }, sockets = 2,
        },
        armor = {
            slot = GLOBAL.EQUIPSLOTS.BODY, prefab = "armorwood", set = "grove",
            stats = { defense = 2 },
        },
        badge = { slot = "badge", stats = { power = 1 } },
    },
    on_change = function(player, gear)
        player.garden_power = gear:stats().power or 0
    end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(player)
        local gear = equipment:attach(player, "garden_guard")
        if gear then gear:equip("badge") end
    end,
})
app:finish()
```

示例中的 `garden_power` 是模组自己的数值。攻击时可以将其作为 `kit.combat:hit` 的 `options.bonus`，见[伤害结算](combat.md)。

## 定义

| 字段 | 用法 |
| --- | --- |
| `id`、`items` | 方案 ID 和非空物品表。物品 ID 在本方案内唯一 |
| `affixes`、`gems` | 词条或宝石 ID 到属性表的映射。全方案共用，各属性名为小写 ID，值为有限数值 |
| `sets` | 套装 ID 到件数门槛的映射。门槛为正整数，每个达到的档位各加一次 |
| `pay(inst, action, id, value)` | 可选服务端扣费回调。检查并扣除材料后返回 true，余额不足时返回 `false, reason` |
| `on_change(inst, gear, reason)` | 绑定、换装、成长、载入或解绑后调用。请从 `gear:stats()` 重算总值，避免重复叠加 |

每个物品必须指定 `slot`。提供 `prefab` 表示使用 DST 背包槽，此时槽名应取 `GLOBAL.EQUIPSLOTS` 的实际值。同一槽里每种预制件只能声明一次。省略 `prefab` 表示使用逻辑槽，可手动穿戴。两种模式不能混用同一个槽。

每件物品可以配置基础属性 `stats`、每级增加的属性 `growth`、强化上限 `max_level`、孔数 `sockets`、所属套装 `set` 及有序词条候选数组 `affixes`。默认初始等级、强化上限和孔数均为 0。词条从列表第一项开始，任意时刻最多启用一个。不同宝石可重复镶嵌，每颗分别结算。

## 控制器

定义注册后调用 `equipment:attach(inst, id)`，同一实体和方案复用同一控制器。客户端、失效实体、需要实体背包却缺少组件时，分别返回 `nil, "client"`、`nil, "invalid"`、`nil, "inventory"`。

| 调用 | 行为 |
| --- | --- |
| `gear:equip(id)`、`gear:unequip(slot)` | 穿上或替换逻辑槽物品、按槽卸下。原版槽请用 DST 自身的穿戴操作 |
| `gear:equipped(slot)` | 当前物品 ID 或 nil |
| `gear:inspect(id)` | 独立的 `level`、`affix` 和 `gems` 快照。可查询未穿戴物品 |
| `gear:stats()` | 返回总属性表和套装件数表。逐件累加基础属性、每级成长乘等级、词条、宝石，最后叠加套装 |
| `gear:upgrade(slot)` | 强化一级，成功返回 `true, 新等级` |
| `gear:reforge(slot, affix)` | 选择候选词条，成功返回 `true, 词条 ID` |
| `gear:socket(slot, gem)` | 在末尾追加宝石，成功返回 `true, 宝石 ID` |
| `gear:unsocket(slot, index)` | 按从 1 开始的序号取下宝石，后续孔位前移。返回的宝石 ID 由模组自行处理入库 |
| `gear:save()`、`gear:load(data)` | 保存成长记录和逻辑槽，载入时重新读取原版槽 |
| `gear:detach()` | 解除监听、清空生效槽并触发一次 `detach` 通知。实体移除时自动执行 |

强化、重铸、镶嵌、拆卸的动作名分别为 `upgrade`、`reforge`、`socket`、`unsocket`。只有通过前置检查才调用一次 `pay`，其 `value` 为动作成功时的第二个返回值。未配置 `pay` 时这些动作免费。空槽、满级、无孔及非法词条等情况返回 `false, 原因`，不会扣费。穿脱、自动同步与读档均不扣费。

扣费期间拒绝重入。模组应在同一回调里确认并完成消耗，失败前避免写入外部状态。扣费或效果回调抛错会向上传递，框架无法撤销已发生的库存事件。逻辑槽代表供该穿戴者选择的装备配置，解锁或拥有条件由服务端调用者验证，勿直接转发客户端指定的物品。

## 存档与验收

同一穿戴者的同种装备共享强化、词条与宝石进度，交给别人时不会移交进度。要让强化跟随某一个实体物品，需将独立记录保存在物品本身的[持久化槽](persistence.md)中。所有操作只修改本模块的记录，原版武器的耐久、图标及基础属性保持原样。

读档通过前置检查后才整体替换，已删除的物品 ID 会跳过。若更新配置减少了孔数、等级上限或移除了仍在使用的词条、宝石，应先迁移旧数据。原版槽依据 `scripts/components/inventory.lua` 的 `GetEquippedItem`、`equip` 及 `unequip` 实时同步。

运行 `lua5.1 tests/run.lua equipment profession` 验证虚拟与原版槽、付费、更换、存档及职业联动。实机联机需复核掉落、装备破损、更换同名装备和重新连接时的服务端属性及客机显示。
