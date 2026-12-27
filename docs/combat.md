# Combat · 自定义伤害与防御

[模块代码](../scripts/mdst/combat.lua) · [晶柱防御](../examples/training/scripts/fk_training/guardian.lua) · [玩家技能](../examples/training/scripts/fk_training/player.lua) · [Boss 调度](boss.md)

通过同一个 Combat 适配器声明攻击、设置目标防御和结算每次命中。框架只处理显式调用 `hit` 的伤害。原版武器、怪物攻击和其他模组的伤害继续走各自的路径。要修改角色的原生面板属性，见[角色战斗属性](character.md#战斗)。

## 接入

以下示例让已有的 `garden_guardian` 实体获得护盾，并为主模拟端的技能回调提供攻击函数。实体还需要 `health` 组件。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.foundations")(app, { "combat" })
app:add("combat", {
    id = "sun_ray", element = "solar", damage = 40,
    crit_chance = .2, crit_multiplier = 1.5, penetration = .5,
    guard = function(attacker, target)
        return attacker ~= nil and attacker:GetDistanceSqToInst(target) <= 100
    end,
})
app:add("hooks", {
    kind = "prefab", target = "garden_guardian", side = "master",
    fn = function(inst)
        local defense = kit.combat:attach(inst)
        defense:set_armor(.2)
        defense:set_resistance("solar", .1)
        defense:set_shield(20)
    end,
})

local function cast(attacker, target)
    return kit.combat:hit("sun_ray", attacker, target, { bonus = 10, multiplier = 1 })
end
-- 在这里把 cast 交给自己的技能或动作处理函数。
app:finish()
```

也可以自己创建 `require("mdst.combat").adapter(random)`，再以优先级 23 调用 `app:use("combat", adapter, 23)`。可选的随机函数不接收参数，返回 0 到 1 之间的值。默认使用 Lua 的 `math.random`。每个应用单独创建适配器。

## 攻击声明

| 字段 | 含义 |
| --- | --- |
| `id`、`damage` | 必填。攻击 ID 在应用内唯一，基础伤害为非负有限数值 |
| `element` | 元素 ID，默认 `physical`。由模组命名，如 `fire`、`ice`，用于匹配抵抗值。点燃、冻结等效果由模组自行添加 |
| `crit_chance`、`crit_multiplier` | 暴击概率 0 到 1，默认 0。暴击倍率不小于 1，默认 2 |
| `penetration` | 穿透目标自定义护甲的比例，0 到 1，默认 0。不会改变 DST 的装备属性 |
| `mode` | 默认 `direct`，也可用 `attack` 或 `pure` |
| `stimuli` | 仅 `attack` 支持，将非空字符串传给 DST 的 `GetAttacked` |
| `guard(attacker, target, options)` | 可选的纯判定函数，返回假值拒绝命中。可在这里核对距离、阵营和冷却等额外条件 |

`hit(id, attacker, target, options)` 必须运行在主模拟端。环境伤害可以省略攻击者，传入 `nil`。`options` 可省略，支持有限数值 `bonus` 和非负的 `multiplier`，默认分别为 0 和 1。请由服务端计算这些参数，不要直接使用客户端传来的伤害数值或实体。

| 路径 | 伤害去向 |
| --- | --- |
| `direct` | 调用 `health:DoDelta`，保留生命组件的吸收，跳过装备和常规受击事件 |
| `attack` | 双方都要有 `combat` 组件。先通过攻击者的 `CanTarget`，再交给目标的 `GetAttacked`，由原生组件继续处理装备、格挡和受击事件。调用方负责距离、出手时机及动画 |
| `pure` | 跳过自定义护甲、元素抗性及生命组件的吸收，保留自定义护盾、无敌、重定向和单次伤害上限 |

## 结算与观察

1. 将 `damage + bonus` 的下限截为零，再乘以 `multiplier`。若随机值小于暴击概率，则乘以暴击倍率。概率为 1 时必定暴击。
2. 除 `pure` 外，乘以 `1 - armor × (1 - penetration)`，再乘以 `1 - resistance`。护甲和抗性默认均为零。
3. 护盾先消耗能吸收的部分。余量大于零时才调用原生组件。原生格挡、重定向或减伤不会退回已消耗的护盾。
4. 成功结算会返回结果表。若目标还在场，也会在目标上发送 `mdst_damage` 事件，参数是同一张结果表，监听者应只读。完全吸收时也有事件。

结果包含 `id`、`mode`、`element`、`attacker`、`critical`、`raw`（暴击后的伤害）、`absorbed`（消耗护盾）、`damage`（提交给引擎的余量）和 `actual`（本次调用前后目标生命的净减少量）。例如上例首次非暴击时，50 点伤害经过两次 0.9 倍减免，扣除护盾 20，最终向引擎提交 20.5 点。

使用 `preview(id, target, options, roll)` 可单独演算，不扣护盾或生命，不执行 `guard` 或有效性检查，结果不含 `attacker`、`actual`。传入固定的 `roll` 可避免消耗随机数。防御数据保存在服务端，客户端预测需另行同步。

`hit` 拒绝结算时返回 `nil, reason`，原因包括 `client`、`unknown_attack`、`invalid_attacker`、`invalid_target`、`invincible`、`pvp_disabled` 和 `denied`。幽灵、传送中、离场、死亡或没有生命组件的目标均被拒绝。不同玩家之间的攻击会检查世界 PvP 设置。无效声明或非法数值属于编程错误，抛出异常。

## 防御与存档

`combat:attach(inst)` 在主模拟端取得该实体的防御控制器，重复调用返回同一实例。首次接入前需成功注册至少一种攻击。实体移除时自动清理。

| 方法 | 作用 |
| --- | --- |
| `set_armor(n)` | 设置 0 到 1 的护甲比例 |
| `set_resistance(element, n)` | 设置 −1 到 1 的对应抗性。负数表示易伤，1 表示全免 |
| `set_shield(n)`、`shield()` | 设置或读取非负护盾点数 |
| `save()`、`load(data)` | 保存或恢复护甲、各元素抗性及剩余护盾。快照与运行数据独立，恢复前完整校验 |
| `detach()` | 解绑并清除本控制器的关联，重复调用安全 |

持久化可在 `persistence` 的保存与加载回调中调用控制器的 `save`、`load`。完整用法见[晶柱示例](../examples/training/scripts/fk_training/guardian.lua)。

## 验证

在仓库根目录执行 `lua5.1 tests/run.lua combat boss`。计算、无敌、原生受击、快照、客户端隔离与 Boss 仇恨均有离线测试。接口参考本机 DST 的 `scripts/components/health.lua`、`combat.lua` 和 `combat_replica.lua`。联机测试还应比较主机和客户端看到的护盾与生命，并用装备、格挡和角色减伤复测原生路径。
