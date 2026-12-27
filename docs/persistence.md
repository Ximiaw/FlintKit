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
| `slot.data` | 当前普通数据。成功读档时替换整张表，应在使用时重新读取 |
| `slot:save()` | 返回形如 `{ version = 2, data = {...} }` 的记录。正常情况下为独立快照 |
| `slot:load(record, newents)` | 按序迁移并验证，成功返回 true。失败返回 false 和错误，旧记录保留，`slot.blocked` 记录原因 |
| `slot:player(userid)` | 按非空用户 ID 取子表。受保护的槽会拒绝此操作 |

版本号为从 1 开始的正整数，省略时为 1。迁移表第 n 项对应的函数 需返回版本 n+1 的完整表。默认值只用于新建槽，已有记录缺少字段时由迁移函数补齐。通过 `validate(data)` 检查业务条件，需返回真值。数据根节点必须为表，支持字符串键或正整数键，值可为布尔、有限数字、字符串和普通表。拒绝循环、元表、过深嵌套、实体、函数及任务句柄。共享子表在快照中会独立复制。

## 与其他模块配合

- 可选 `save(inst, data)` 返回一张要保存的表。例如把 `inst.buffs:save()` 和 `inst.skills:save()` 分别放在两个键下。没有回调时直接快照 `slot.data`。
- 可选 `load(inst, data, newents)` 在迁移和校验成功后调用。此时可将对应数据交给各控制器的 `load`。新的玩家没有记录时不调用。需要引用重建时使用游戏原生 `OnLoadPostPass`。
- 遇到更新版本、迁移缺失、迁移抛错或数据验证失败时，触发 `on_error(inst, message)` 或输出日志。后续保存沿用原记录，直到一次成功加载。业务回调自身抛错会传播，已经施加的游戏效果不会自动撤销。
- 接口依据为本机 DST 的 `entityscript.lua` 中 `GetPersistData`、`SetPersistData` 及 `prefabs/player_common.lua`。原有 `OnSave` 和 `OnLoad` 先运行，参数及返回的引用原样保留，再按挂载顺序处理各槽。存档键为 `mdst_save_<id>`，请使用模组前缀。后续覆盖回调时须保留已有调用链。

默认情况下，业务 `load` 回调的异常向上传播。若需要在某个控制器拒绝存档时保留原记录，可为槽声明 `protect_load = true`。此时回调抛错与解码失败走相同的保护流程。返回 false 本身不会抛错，可用 `assert(controller:load(data))` 明确拒绝。保护只覆盖槽的数据，外部副作用需自行处理。星火远征在该槽受保护期间禁止所有操作。
