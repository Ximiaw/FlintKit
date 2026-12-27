# Boss · 多阶段战斗控制器

[模块代码](../scripts/mdst/boss.lua) · [共鸣晶柱示例](../examples/training/scripts/fk_training/guardian.lua) · [自定义伤害](combat.md)

控制器可以挂在带有 `health` 的单个怪物或建筑上，根据剩余血量切换技能序列，按仇恨选取目标，并在死亡时结算一次。移动、碰撞、动画和技能效果由实体自身的行为树、状态图或技能回调处理。多体节的宝石排列与连消可另用 [mdst.chain](architecture.md#可选玩法模块)。

## 接入

下面为已有的 `garden_guardian` 实体设置两个阶段。首次受击后瞄准攻击者，生命降至一半后加快出手，累计战斗一分钟后狂暴。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.foundations")(app, { "combat", "boss" })
app:add("combat", { id = "spark", damage = 12, element = "light" })
app:add("boss", {
    id = "guardian", range = 14, enrage_after = 60,
    phases = {
        { at = 1, interval = 5, skills = { "zap" } },
        { at = .5, interval = 3, skills = { "zap", "flare" } },
    },
    skills = {
        zap = function(inst, target)
            kit.combat:hit("spark", inst, target)
        end,
        flare = function(inst, target, fight)
            kit.combat:hit("spark", inst, target, { multiplier = fight.enraged and 2 or 1.5 })
        end,
    },
    on_phase = function(inst, index)
        inst:PushEvent("garden_phase", { index = index })
    end,
    on_victory = function(inst)
        inst:PushEvent("garden_victory")
    end,
})
app:add("hooks", {
    kind = "prefab", target = "garden_guardian", side = "master",
    fn = function(inst)
        inst.garden_fight = kit.boss:attach(inst, "guardian")
    end,
})
app:finish()
```

手动安装时，先创建 `local bosses = require("mdst.boss").adapter()`，再调用 `app:use("boss", bosses, 26)`。每个应用创建独立适配器。注册时通过上下文取得模拟时钟 `GetTime`，并检查声明、技能引用和重名。

## 规则声明

| 字段 | 约定 |
| --- | --- |
| `id` | 应用内唯一的 Boss ID |
| `phases` | 非空有序数组。第一阶段的 `at` 必须为 1，后续为严格递减的正数。每阶段有正数 `interval` 和非空 `skills` 列表 |
| `skills` | 技能 ID 到函数的映射。每次调用 `fn(inst, target, fight)`。阶段中的同一 ID 可出现多次 |
| `range` | 水平索敌半径，默认 20 个世界单位。边界算在范围内 |
| `auto_target` | 默认关闭。开启后，仇恨表无合格目标时从 `AllPlayers` 中寻找最近的合格玩家 |
| `can_target(inst, target, fight)` | 可选的额外判定，如排除同阵营目标。判定可能被多次调用，请保持只读 |
| `enrage_after` | 在场且有目标时累计的秒数。省略则不触发狂暴 |
| `enrage_multiplier` | 狂暴时对本轮剩余时间及后续间隔乘以该正数，默认 0.5 |
| `on_phase(inst, index, fight)` | 切换到新阶段时调用。初次接入、读档时不会补发 |
| `on_enrage(inst, fight)` | 首次达到狂暴时间时调用 |
| `on_victory(inst, fight)` | 收到实体的死亡事件时触发一次。建议在此结算奖励，普通移除不触发 |

阶段按 `health:GetPercent()` 计算。生命百分比小于或等于某个门槛就进入该阶段。治疗不会退回旧阶段，一次重击跨过多个门槛会直接进入最终命中的阶段。切换时重新从第一个技能开始，等待新阶段的完整间隔。致死伤害直接结算胜利。

控制器每 0.25 模拟秒检查一次目标，按 `GetTime()` 的实际差值更新计时。首个技能也需等待一次间隔。技能按列表顺序循环，卡顿后一次最多释放一个。调用前已推进序列，回调返回值不影响下一轮。若技能使用 `mdst.skill`，请协调两个模块的冷却时间。

## 仇恨与生命周期

`bosses:attach(inst, id)` 在主模拟端返回控制器，客户端返回 `nil, "client"`。无效实体或缺少生命组件时返回 `nil, "invalid_boss"`。同一适配器在同一实体上只能绑定一个定义，重复绑定相同定义会返回现有实例。

- `fight:add_threat(target, amount)` 增加正数仇恨，目标不合格时返回 false。可在召唤时先对召唤者加 1 点仇恨。
- `fight:target()` 返回分数最高的目标，同分时先进入仇恨表者优先。移除、离开半径、死亡、幽灵、`INLIMBO`、`notarget` 或额外判定失败都会清除对应记录。
- 原生 `attacked` 事件按结算伤害增加仇恨，至少 1 点。Combat 的直伤和纯伤使用 `mdst_damage` 中的实际伤害加吸收量。原生攻击若被自定义护盾完全吸收，也会计入仇恨。普通攻击不会重复计数。
- `fight:forget(target)` 清除指定仇恨。启用自动索敌后，该目标仍可能因距离最近而被选中。选择只影响本控制器的技能，不改动原生 AI 的攻击目标。
- 没有合格目标时，施法和狂暴计时暂停。关闭自动索敌时也会停止周期任务，下次产生仇恨时重新启动。
- `fight.phase`、`fight.elapsed`、`fight.enraged`、`fight.won` 表示当前阶段、累计战斗秒数、狂暴状态和胜利状态。死亡立即停表并清空仇恨。实体移除时自动释放监听与任务，也可手动调用 `fight:detach()`。

## 存档与验证

`fight:save()` 返回包含定义 ID、阶段、技能游标、剩余时间、累计时间、狂暴和胜利标记的快照。用 `fight:load(data)` 恢复。加载前检查 ID、阶段、技能下标和数据类型，已结算的控制器不会被旧快照重新开启。生命由原生组件保存。仇恨表不存入实体引用，读档后需要重新获取目标。若技能序列或阶段数量发生变化，请在持久化模块中迁移阶段与游标。

控制器的胜利标记只属于当前实体。若怪物死亡后会被游戏删除，且需要在读档后阻止重新生成，应将胜利记录写入持久存在的世界或生成点。复用晶柱示例时，注意它允许重复训练。

在根目录执行 `lua5.1 tests/run.lua boss combat`。离线测试覆盖声明预检、仇恨排序、阶段跳转、暂停、狂暴、存档恢复、胜利幂等及客户端隔离。接口参考本机 DST 的 `scripts/entityscript.lua`、`scripts/components/health.lua` 和 `scripts/components/combat.lua`。实机建议测试两个攻击者交替拉仇恨、脱战再进入、跨阶段读档及致死瞬间的掉落与网络显示。
