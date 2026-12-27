# Persistence · 实体存档与迁移

[返回首页](../README.md) · [训练场玩家](../examples/training/scripts/fk_training/player.lua) · [训练场晶柱](../examples/training/scripts/fk_training/guardian.lua)

`mdst.persistence` 把一份有版本号的普通 Lua 数据挂到实体、玩家或世界上。它沿用 DST 的存档时机，不自行读写文件。只在主模拟端挂载。数据随所属实体保存，临时实体不会因此变成持久实体。

## 玩家数据

以下代码放在 `modmain.lua`。新玩家从独立的默认值开始。版本 1 只保存过 `xp`，版本 2 新增了 `wins`。

```lua
local app = require("mdst").new(env)
local store = require("mdst.foundations")(app, { "persistence" }).persistence

app:add("persistence", {
    id = "garden_profile", version = 2,
    defaults = { xp = 0, wins = 0 },
    migrations = {
        [1] = function(old)
            old.wins = 0
            return old
        end,
    },
    validate = function(d)
        return type(d.xp) == "number" and d.xp >= 0
            and type(d.wins) == "number" and d.wins >= 0
    end,
})
app:add("hooks", {
    kind = "player", side = "master",
    fn = function(player)
        player.garden_profile = store:attach(player, "garden_profile")
    end,
})
app:finish()
```

运行时用 `player.garden_profile.data.xp` 读写经验。若希望同一个世界中不同角色共享同一账号的进度，可在世界实体上挂槽，使用 `slot:player(player.userid)` 获取或创建该用户的表。此方法占用 `data.users`。每个分片分别存储，跨分片同步需要另行设计。不要将来自客户端的任意字符串作为用户 ID。

## 接口

| 调用 | 含义 |
| --- | --- |
| `store:attach(inst, id)` | 在玩家或实体初始化时挂载，重复调用返回相同对象。客户端返回 `nil, "client"`。在引擎读档之后才挂载会错过恢复时机 |
| `store:load_group(owner, names, data, fields)` | [组合读档](#组合读档)。先检查全部控制器，再一起替换运行时数据，最后发送通知 |
| `slot.data` | 当前普通数据。成功读档时替换整张表，应在使用时重新读取 |
| `slot:save()` | 返回形如 `{ version = 2, data = {...} }` 的记录。正常情况下为独立快照 |
| `slot:load(record, newents)` | 按序迁移并验证，成功返回 true。失败返回 false 和错误，旧记录保留，`slot.blocked` 记录原因 |
| `slot:player(userid)` | 按非空用户 ID 取子表。受保护的槽会拒绝此操作 |

版本号为从 1 开始的正整数，省略时为 1。迁移表第 n 项对应的函数需返回版本 n+1 的完整表。默认值只用于新建槽，已有记录缺少字段时由迁移函数补齐。通过 `validate(data)` 检查业务条件，需返回真值。数据根节点必须为表，支持字符串键或正整数键，值可为布尔、有限数字、字符串和普通表。拒绝循环、元表、过深嵌套、实体、函数及任务句柄。共享子表在快照中会独立复制。

## 与其他模块配合

- 可选 `save(inst, data)` 返回一张要保存的表。例如把 `inst.buffs:save()` 和 `inst.skills:save()` 分别放在两个键下。没有回调时直接快照 `slot.data`。
- 可选 `load(inst, data, newents)` 在迁移和校验成功后调用。此时可将对应数据交给各控制器的 `load`。新的玩家没有记录时不调用。需要引用重建时使用游戏原生 `OnLoadPostPass`。
- 遇到更新版本、迁移缺失、迁移抛错或数据验证失败时，触发 `on_error(inst, message)` 或输出日志。后续保存沿用原记录，直到一次成功加载。业务回调自身抛错会传播，已经施加的游戏效果不会自动撤销。
- 接口依据为本机 DST 的 `entityscript.lua` 中 `GetPersistData`、`SetPersistData` 及 `prefabs/player_common.lua`。原有 `OnSave` 和 `OnLoad` 先运行，参数及返回的引用原样保留，再按挂载顺序处理各槽。存档键为 `mdst_save_<id>`，请使用模组前缀。后续覆盖回调时须保留已有调用链。

默认情况下，业务 `load` 回调的异常向上传播。若需要在某个控制器拒绝存档时保留原记录，可为槽声明 `protect_load = true`。此时回调抛错与解码失败走相同的保护流程。返回 false 本身不会抛错，可用 `assert(controller:load(data))` 明确拒绝。保护只覆盖槽的数据，外部副作用需自行处理。星火远征在该槽受保护期间禁止所有操作。

## 组合读档

同一份玩家存档含有商店、任务和胜场时，在 `load` 内调用一次 `load_group`。若任务记录损坏，商店余额和胜场也保持原值。下例假设玩家初始化时已把商店、任务控制器和初始胜场放在 `player.garden` 中，并挂载了 `garden_progress` 槽。完整接入见[蛾灯守夜人](../examples/vigil/scripts/fk_vigil/players.lua)。

```lua
local names = { "shop", "quest" }
app:add("persistence", {
    id = "garden_progress", protect_load = true,
    validate = function(d)
        return type(d.wins) == "number" and d.wins >= 0 and d.wins % 1 == 0
    end,
    save = function(player)
        local s = player.garden
        return { shop = s.shop:save(), quest = s.quest:save(), wins = s.wins }
    end,
    load = function(player, data)
        store:load_group(player.garden, names, data, { "wins" })
    end,
})
```

须在至少注册一个存档声明的主模拟端使用。传入持有控制器的状态表 `owner`、有序键名数组 `names` 和迁移后的 `data`。可选数组 `fields` 指定一并写回 `owner` 的普通字段，业务范围由槽的 `validate` 把关。每个键都必须有对应数据，允许 `false`。不能重复列出同一键或同一控制器，不能在回调中递归恢复同一状态表。

1. **准备**。依序调用 `owner[key]:prepare_load(data[key])`，各控制器只读取独立快照并提出变更。若任一控制器拒绝或输入结构有误，`load_group` 抛出错误。此时所有控制器、计时器、普通字段均保持原样，也没有通知。配合 `protect_load` 使用时，`slot:load` 返回 `false, message`，后续保存保留原记录。
2. **提交**。所有检查通过后统一替换字段，不调用业务回调。使用原来的控制器实例、元表和事件监听。
3. **通知**。按 `names` 顺序恢复计时器、发出变更通知。此时回调可读取整组新数据。增益的 `clear` 通知按参数中的层数 0 撤销旧效果，`stacks(id)` 此时已指向新状态。建议等 `load_group` 返回后再统一刷新界面。

成功返回 `true`。通知抛错时继续处理其余控制器，返回 `true, warning` 并输出 `[mdst.persistence]` 日志。新数据已经提交，需排查对应的效果或计时器。组合读档的保证限于一次调用内的准备和字段提交，不跨槽、分片或多次调用。引擎操作、通知和提交后执行的其他代码无法自动撤销。把所有可能拒绝存档的检查放在准备阶段。

### 扩展控制器

内置支持经济、装备、职业、任务、技能、增益、属性、防御、Boss、副本控制器和[奖励账本](../scripts/mdst/rewards.lua)。各自沿用直接调用 `:load()` 时的校验规则和状态限制。自定义控制器可实现下列方法。

```lua
function Counter:prepare_load(data)
    if self.busy then return false, "busy" end
    assert(type(data.count) == "number" and data.count >= 0, "invalid count")
    return {
        set = { count = data.count },
        clear = { "last_target" },
        notify = function() self:refresh() end,
    }
end
```

`prepare_load` 必须无副作用，拒绝时返回 `false, reason` 或抛错。成功时返回普通表。必填 `set` 为写入当前控制器的字段表，可选 `clear` 为置空的字段名数组，两者不可重叠。只列出已验证的自有字段，禁止直接把存档表当成 `set`。提交按字段直接写入，绕过 `__newindex`。可选无参函数 `notify` 负责提交后的效果。只提供 `:load()` 的控制器会在准备时被拒绝。

在仓库根目录运行 `lua5.1 tests/run.lua persistence vigil`，可检查损坏的末项、旧计时器、完整状态通知和受保护槽恢复。
