# 职业、经验与转职

[返回首页](../README.md) · [装备成长](equipment.md) · [主动与被动技能](skill.md) · [星火远征示例](../examples/expedition/scripts/fk_expedition/growth.lua)

`mdst.profession` 将升级曲线、角色职业和可转职路径放在同一个方案中。按实体独立记录当前职业、等级和本级经验，属性与技能每次从当前职业重新计算。适合按角色培养，也可将多个独立方案挂到同一实体上。

## 学徒转成守星者

下面的示例在服务端监听模组自己的 `garden_training` 事件。每次训练增加 5 经验，达到 2 级且持有 `garden_oath` 标签时，可以转为守星者。服务端在转职入口调用 `player.garden_career:promote("keeper")` 即可。

```lua
local app = require("mdst").new(env)
local jobs = require("mdst.profession").adapter()
app:use("profession", jobs, 27)
app:add("profession", {
    id = "garden_path", start = "apprentice", xp = { 10, 15, 20, 25 },
    roles = {
        apprentice = {
            growth = { power = 1 },
            skills = { attune = 2 },
            branches = {
                keeper = {
                    level = 2, skill = "attune",
                    condition = function(player)
                        return player:HasTag("garden_oath"), "oath"
                    end,
                },
            },
        },
        keeper = { base = { power = 2 }, growth = { power = 3 }, skills = { attune = 2, flare = 4 } },
    },
    on_change = function(player, job)
        player.garden_power = job:stats().power or 0
    end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(player)
        player.garden_career = jobs:attach(player, "garden_path")
        player:ListenForEvent("garden_training", function(inst)
            inst.garden_career:gain(5)
        end)
    end,
})
app:finish()
```

## 配置和成长规则

| 字段 | 含义 |
| --- | --- |
| `id`、`start` | 唯一方案 ID 和起始职业 ID |
| `xp` | 正整数数组，依次表示每次升级所需的经验。长度加 1 即为等级上限，空表表示只有 1 级 |
| `roles` | 以职业 ID 为键的声明表，所有职业必须能从起始职业到达 |
| `on_change(inst, job, reason, previous)` | 绑定、获得经验、升级、转职、载入、解绑时分别传入 `attach`、`gain`、`level`、`promote`、`load`、`detach`。第四个参数为旧进度快照，首次绑定时为空 |

每个职业可提供以下四个字段。

- `base` 和 `growth` 都是以属性名为键的数值表。每项属性等于基础值加上每级成长乘以等级减一，缺失项按 0 处理。
- `skills` 将每个技能 ID 映射到解锁等级，例如 `{ flare = 4 }` 表示从 4 级开始可用。转职后只按新职业的列表判定，需保留的技能应在两个职业内都声明。
- `branches` 以目标职业 ID 为键，每条边必填 `level`。可附加本职业的前置技能 `skill`，以及 `condition(inst, job, target)` 纯判断回调。回调可以返回 `false, reason`，不得在其中扣费或修改玩家状态。相互转职需要在两个职业内分别声明路径。

## 运行时接口

至少注册一个方案后调用 `jobs:attach(inst, id)`，重复调用取得同一个控制器。非主模拟端和失效实体分别返回 `nil, "client"` 和 `nil, "invalid"`。

| 调用 | 行为 |
| --- | --- |
| `job:progress()` | 取得 `role`、`level`、`xp` 和 `needed`，其中 `needed` 是本级升级总需求，满级时为空 |
| `job:gain(amount)` | 增加正整数经验，允许连续升级，返回 `true, 升级数`。一次调用只触发一次变更回调。到达满级后多余经验清零，再次增加返回 `false, "max_level"` |
| `job:stats()` | 当前职业生效的属性表副本。解绑后为空表 |
| `job:has_skill(id)` | 当前职业和等级是否解锁该技能 |
| `job:sync_skills(controller)` | 调用 Skill 控制器的 `set_enabled`，启用或禁用本方案管理的技能，保留其他技能和冷却 |
| `job:can_promote(id)` | 检查转职路径、等级、前置技能、动态条件，失败时返回 `false` 和原因 |
| `job:promote(id)` | 重新检查，成功后保留等级和当前经验，切换职业及成长曲线 |
| `job:save()`、`job:load(data)` | 保存或替换本实体职业进度 |
| `job:detach()` | 清除绑定并撤销本控制器生效的属性。实体移除时自动执行 |

技能 ID 也可以只作解锁标识。若使用 Skill 模块执行效果，需另行声明实际技能，先绑定技能控制器，再在职业 `on_change` 中调用 `job:sync_skills(player.garden_skills)`。同步只影响本方案各职业声明过的 ID。不同职业方案应管理互不重复的技能。读档时先恢复技能冷却，再恢复职业以覆盖对应技能的开关。模组负责更新真实战斗属性以及同步客户端展示。

## 存档与验收

可以将 `job:save()` 交给[持久化模块](persistence.md)保存。读档校验职业是否存在、等级能否通过职业路径及前置技能到达、经验是否落在当前等级的合法范围。不会再次执行转职条件或发放升级奖励。调整职业 ID 或经验曲线时应先迁移旧存档。

运行 `lua5.1 tests/run.lua profession` 覆盖分支、越级、条件拒绝、冷却控制器联动、载入合法性和星火远征成长。实机需复核双端同步、重新连接和死亡复活时是否重复授予经验。请在服务端根据可信事件决定经验值及目标职业，避免接受未经验证的客户端经验数值。
