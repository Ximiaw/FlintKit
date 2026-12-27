# WorldGen · 地皮、房间与地图区域

[框架源码](../scripts/mdst/worldgen.lua) · [完整星林声明](../examples/expedition/modworldgenmain.lua) · [按地形找落点](../examples/expedition/scripts/fk_expedition/travel.lua)

将此例写在 `modworldgenmain.lua`。它会在默认地表的 `Make a pick` 区域增加一间草地房间，使用原版地皮。房间、区域和地皮的 ID 应有自己的模组前缀。

```lua
local app = require("mdst").new(env)
app:use("worldgen", require("mdst.worldgen").adapter(), 27)
app:add("worldgen", {
    id = "garden_map",
    rooms = {{
        id = "garden_meadow", tile = "GRASS",
        insert_into = { ["Make a pick"] = 1 },
        data = {
            colour = { r = .25, g = .6, b = .35, a = 1 },
            contents = { countprefabs = { flower = 5, sapling = 3 } },
        },
    }},
})
app:finish()
```

## 从声明到地图

同一声明内按下列顺序提交。配置会复制后再补齐地皮编号和房间表。同批次预检失败时不会调用任何注册 API。

| 数组 | 字段与调用 |
| --- | --- |
| `tiles` | `id` 转大写后注册。`range` 默认 LAND，也支持 OCEAN、NOISE 和 IMPASSABLE。`ground`、`minimap` 各含 `name`、`noise_texture`。可选 `data`、`turf` 传给 `AddTile`，禁止自行分配 `old_static_id` |
| `rooms` | `id`、`tile` 和 `data.contents` 必填。`tile` 可引用已有地皮或本声明中新建的地皮。`data.value` 从 `WORLD_TILES` 解析。`insert_into` 可按区域名指定数量，通过 `AddTaskPreInit` 合入，保留已有同名项 |
| `tasks` | `id`、背景 `tile`、`rooms` 和 `data.background_room` 必填。`rooms` 映射本声明的房间 ID 到数量，额外原版房间放在 `data.room_choices`。`locks`、`keys_given` 等放在 `data`。`tasksets` 是要追加的任务集名称数组，重复应用不会重复追加 |
| `patches` | 每项提供 `kind`、`target`、`fn(def)`。`room`、`task`、`taskset`、`level` 分别对应四种 `Add…PreInit` 回调。回调需自行保证可重复调用 |

数量使用正整数或引擎支持的回调。房间的 `distributepercent` 取 0 到 1。引擎负责具体布局、已有区域名称、原版资源、可放置空间与回调执行，预检无法保证每个预制件都能放下。参考本机 DST 的 `modutil.lua`、`tilemanager.lua`、`tiledefs.lua`、`map/tasks` 和 `map/tasksets`。

**使用独立新档。** 已生成地图不会追加新区域。地皮编号由引擎分配，勿硬编码进存档或对已用自定义地皮的世界直接停用模组。独立的生成环境和游戏环境分别创建应用，不传递控制器、世界句柄或玩家引用。星火远征只向 `default` 地表任务集追加区域，不修改洞穴任务集。

运行 `lua5.1 tests/run.lua worldgen` 检查注册顺序、重复挂接和失败无副作用。实际布局与地皮可用[专服演示](expedition.md#离线专服自检)复核。
