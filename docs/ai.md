# AI · 行为树、状态机与选敌

[模块源码](../scripts/mdst/ai.lua) · [星火守卫示例](../examples/expedition/scripts/fk_expedition/ruins.lua) · [房间控制器](dungeon.md) · [Boss 阶段与仇恨](boss.md)

AI 控制器以实体为单位运行，负责选择目标、执行行为树和切换逻辑状态。每个实体有自己的计时器、等待进度、冷却与黑板。移动、攻击和动画通过回调交给原生组件或模组处理。守卫的示例只改变朝向、颜色和防御，不会给原生怪物新增行为。

## 接入

下面给已有的 `garden_sentry` 安装警戒和追踪两个状态。有人进入范围时朝向最近的玩家。连续跟踪同一目标 2 秒后，每 4 秒最多发送一次自定义事件。失去目标后返回警戒状态。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.adventure")(app, { "ai" })
local function found(inst, target) return target ~= nil end

app:add("ai", {
    id = "sentry", initial = "idle", range = 10,
    states = {
        idle = {
            tree = { kind = "sequence", children = {
                { kind = "condition", fn = found },
                { kind = "transition", to = "track" },
            } },
        },
        track = {
            tree = { kind = "selector", children = {
                { kind = "sequence", children = {
                    { kind = "condition", fn = found },
                    { kind = "action", fn = function(inst, target)
                        inst:FacePoint(target.Transform:GetWorldPosition())
                    end },
                    { kind = "wait", seconds = 2 },
                    { kind = "action", fn = function(inst, target, agent)
                        if agent:elapsed() >= (agent.memory.next_signal or 0) then
                            agent.memory.next_signal = agent:elapsed() + 4
                            inst:PushEvent("garden_alert", { target = target })
                        end
                    end },
                } },
                { kind = "transition", to = "idle" },
            } },
            exit = function(inst, next_state, agent) agent.memory.next_signal = nil end,
        },
    },
})
app:add("hooks", {
    kind = "prefab", target = "garden_sentry", side = "master",
    fn = function(inst) inst.garden_ai = kit.ai:attach(inst, "sentry") end,
})
app:finish()
```

也可使用 `app:use("ai", require("mdst.ai").adapter(), 27)` 安装单个适配器，保留适配器实例用于 `attach`。预检要求 `GetTime`，会检查 ID、节点类型、分支、状态引用和回调。树的最大深度为 32，循环引用会被拒绝。

## 如何选敌

| 配置 | 规则 |
| --- | --- |
| `id`、`initial`、`states` | 应用内唯一 ID、初始状态 ID 和状态映射。每个状态必须声明 `tree` |
| `interval`、`manual` | 默认每 0.25 模拟秒运行一轮。间隔必须为正。设为 `manual = true` 时由调用方执行 `agent:tick()` |
| `range` | 水平距离上限，默认 16，包含边界 |
| `candidates(inst, agent)` | 返回实体数组。省略时查找 `AllPlayers`。个人挑战可返回 `{ inst.owner }` |
| `filter(inst, candidate, agent)` | 返回真值才纳入排序，可筛选阵营、可见性或调用原生 `inst.components.combat:CanTarget(candidate)` |
| `score(inst, candidate, agent)` | 返回有限数，分数高者优先。默认均为零，再按距离、候选数组顺序选取 |

默认排除自身、无效实体、死亡、幽灵、`INLIMBO`、`notarget` 和范围外的目标。可传入没有生命组件的道具或地标。每轮重新选敌，回调中的 `target` 可能为空。候选、筛选和评分函数只做读取，以便同一轮安全重复查询。

## 行为树节点

行为树每轮从根重新判断。节点返回 `true` 表示成功，`false` 表示失败，`"running"` 表示仍在执行。序列会重跑等待节点前的动作，适合持续转向或检测条件，扣费和掉落等一次性操作应放在完成条件后。

| `kind` | 其他字段和行为 |
| --- | --- |
| `selector` | `children` 为非空数组。按序尝试，遇到成功或运行中即返回，全部失败才失败 |
| `sequence` | `children` 为非空数组。按序执行，遇到失败或运行中即返回，全部成功才成功 |
| `condition` | `fn(inst, target, agent)` 返回真值则成功 |
| `action` | 相同签名，可返回三种结果。无返回值视为成功 |
| `wait` | 等待正数 `seconds`。切换目标、离开分支或切换状态时中断。连续等待节点按序计时 |
| `cooldown` | 包裹单个 `child`，子节点成功后冷却 `seconds` 秒。冷却中返回失败，可由选择器尝试其他行为 |
| `transition` | 将逻辑状态切换到 `to` 指定的 ID，立即结束旧树的本轮执行 |

## 实例与原生接口

- `kit.ai:attach(inst, id)` 在主模拟端挂接。同一实体重复挂同一 ID 会得到同一个控制器。客户端返回 `nil, "client"`。
- `agent:pick()` 查询当前最佳候选。`agent.target` 表示最近一次决策所选目标。`agent.memory` 为实体独享的自定义黑板，跨状态保留。
- `agent:transition(id)` 先执行旧状态的 `exit(inst, next_state, agent)`，再进入新状态的 `enter(inst, previous_state, agent)`。同名切换和回调内嵌套切换被拒绝。初始进入时上一状态为空。等待和冷却在切换时重置。
- `agent.state` 与 `agent:elapsed()` 返回状态名与本状态经过的模拟秒数。手动模式仍使用游戏时钟。
- `agent:detach()` 停止任务、解绑监听、退出当前状态。实体死亡和移除也会清理。若角色支持复活，应在复活后重新挂接。
- 需要原生角色行为时，可在动作回调里调用 `inst:PushEvent`、`inst:FacePoint` 或已检查存在的 `inst.components.combat:SetTarget(target)`。如原生 Brain 也在发出移动指令，可使用手动模式，把 `tick` 放到原生决策回调里。框架不会替换原生 Brain 或 StateGraph。

接口参考本机 DST 的 `scripts/entityscript.lua` 和 `scripts/components/combat.lua`。运行 `lua5.1 tests/run.lua ai dungeon` 验证节点预检、选敌、等待中断、状态切换、冷却隔离和主从端边界。联机时另检查守卫朝向、动画及主人离场后的清理。
