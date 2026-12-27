# 架构与扩展

[回到首页](../README.md) · [内置模块](modules.md) · [迁移说明](migration.md)

## 从声明到生成

```text
modmain.lua
  ├─ mdst.new(env, args)             建立应用与独立上下文
  ├─ app:add(...) / builder:new()    记录配置和声明序号
  └─ app:finish()
       ├─ prepare                    排序、检查、生成注册函数
       └─ register                   写文案、安装回调、创建预制件定义
            ├─ 直接模式              RegisterPrefabs
            └─ prefab_file 模式      追加 PrefabFiles
                  └─ 游戏加载文件 → mdst.export → 引擎注册
                                      └─ 每次生成实体时执行构造函数
```

[应用](../scripts/mdst.lua)管理声明顺序和生命周期。[上下文](../scripts/mdst/context.lua)负责访问游戏、检查 ID 和处理共享资源。每个内置模块只处理一个领域。模块按需加载，单纯调用 `require("mdst")` 不会注册游戏内容。

模组自己持有应用。无需跨文件共享全局变量，也不要在各文件分别调用 `finish`。

```lua
-- modmain.lua
local app = require("mdst").new(env, { locale = "zh" })
require("garden.items")(app)
require("garden.recipes")(app)
app:finish()
```

```lua
-- scripts/garden/recipes.lua
return function(app)
    app:recipes():new()
        :set_name("garden_twine")
        :add_ingredient("cutgrass", 2)
        :set_config({ product = "rope" })
        :finish()
end
```

上面假设还提供了同样返回函数的 `scripts/garden/items.lua`。用模组专属目录和 ID 前缀，避免多个模组的 Lua 模块缓存和游戏注册名碰撞。若要混用不兼容版本，请在打包时一并更名入口、目录和内部 `require` 路径。

## 应用 API

| 调用 | 结果 |
| --- | --- |
| `mdst.new(env, args)` | 新应用。传入 `modmain.lua` 的 `env`，可选参数表默认 `{}` |
| `app:args(t)` | 替换参数表。无参数时重置为空表。已声明的回调也使用最终参数 |
| `app:module(name)` | 取得该模块的构建器。内置模块还可直接使用 `app:character()` 等同名方法 |
| `builder:new(config)` | 追加一条声明，返回可修改的新构建器。可连续调用多次 |
| `builder:finish()` | 返回所属应用。声明在 `new` 时已经入队 |
| `app:add(name, config)` | 表形式声明，返回应用 |
| `app:use(name, adapter, priority)` | 安装一个扩展。仅对这个应用生效，优先级默认 100 |
| `app:prefab_file(id)` | 选择本应用的延迟加载文件，参数不含目录和扩展名 |
| `app:prepare()` | 可选。只进行预检，成功后冻结声明。仅在 open 状态可调用 |
| `app:finish()` | 自动预检并执行注册。成功后再次调用直接返回原应用 |
| `app:send(to, namespace, name, ...)` | 应用完成注册后发送 [RPC](modules.md#跨端消息) |

配置顶层会浅拷贝，嵌套对象可能包含带元表的游戏对象或回调，仍由调用者和框架共享。传入后请将嵌套表和参数视为只读。单个实体的可变数据应放在实例或组件上。框架不深拷贝或冻结引擎对象。

### 执行顺序

按下表从小到大执行。优先级相同时保留源声明顺序。错误中的索引始终是应用中从 1 开始的原始声明序号。

| 优先级 | 模块 | 注册内容 |
| --- | --- | --- |
| 10、20 | resources、strings | 资源与独立文案 |
| 30、35 | hooks、rpc | 游戏回调和网络消息 |
| 40、50 | prefabs、character | 预制件、角色及基础皮肤 |
| 60、70 | filters、recipes | 制作筛选器和配方 |
| 80 | cooking | 食材、料理 |

状态通过 `app.state` 观察。正常路径为 `open → prepare → ready → register → finished`。预检会解析 API、调用部分模块加载器和构造器（如 Ingredient），内置模块都通过检查后才开始注册。预检或注册抛错会进入 `failed`，阻止重入和重放。部分引擎 API 可能立即执行用户回调，已经写入游戏的内容无法通用回滚。修正配置后在干净的游戏环境重新初始化。

### 两种预制件注册方式

推荐使用 [PrefabFiles 示例](../examples/workshop/scripts/prefabs/mdst_workshop_items.lua)。框架先收集定义，成功后把文件名追加到 `env.PrefabFiles`，原有列表会保留。游戏随后加载同名文件，文件必须用 `return` 原样返回 `mdst.export(id)` 的多个返回值。不要额外套表或括号。与应用不同，待导出队列会跨文件共享，以唯一文件名索引，每个批次只消费一次。相同名称的待处理批次会报错。没有预制件时不会添加文件。

不指定文件时，框架保留旧版直接调用 `RegisterPrefabs` 的路径。这个时点可能早于其他模组安装回调，也绕开了引擎对模组预制件依赖、资源查找和卸载的统一处理。可对照公开镜像的 [ModWrangler:RegisterPrefabs](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/scripts/mods.lua#L599-L640) 与 [LoadPrefabFile](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/scripts/mainfunctions.lua#L133-L167)。

## 实现自定义模块

例如给已有的组件注册客户端副本。下例只声明组件可复制，模组仍需实现 `scripts/components/garden_meter.lua` 和相应的副本文件。

```lua
local mdst = require("mdst")
local check = require("mdst.check")
local app = mdst.new(env)

local replica = { methods = {} }

function replica.methods:set_name(name)
    self.config.name = name
    return self
end

function replica.prepare(ctx, config)
    local name = check.id(config.name, "replica.name")
    ctx:claim("replica", name)
    local add = ctx:api("AddReplicableComponent")
    return function()
        add(name)
    end
end

app:use("replica", replica, 25)
app:module("replica"):new():set_name("garden_meter"):finish()
app:finish()
```

`methods` 可省略，此时调用者可用 `app:add("replica", { name = "garden_meter" })`。避免占用 `new`、`finish`、`app`、`name`、`entry`、`index`、`config` 和 `register`。扩展的 `prepare` 必须返回无参函数。把会改变游戏状态的操作放入这个函数。只需要组织多个已有声明时，使用普通 Lua 函数接收应用即可。

### 上下文与检查器

| 接口 | 用途 |
| --- | --- |
| `ctx.env`、`ctx.global`、`ctx.args` | 模组环境、游戏全局表和最终参数 |
| `ctx:get(key)` | 先读 env，再读 GLOBAL，均用 rawget 以避开严格全局变量检查。找不到时返回 nil |
| `ctx:need(key)`、`ctx:api(key)` | 前者要求值存在，后者额外要求函数或可调用对象 |
| `ctx:module(path)` | 优先用环境的 require 加载模块 |
| `ctx:claim(kind, id)` | 在当前应用内检查同类重名。角色、基础皮肤、预制件共用 prefab 类别 |
| `ctx:text(path, text)` | 预检 STRINGS 路径并返回写入函数。路径为非空字符串数组 |
| `ctx:registrar()` | 返回预制件注册函数，同时兼容两种注册模式 |
| `ctx:assets(list)`、`ctx:minimap(path)` | 在注册阶段追加资源、注册小地图图集。用到小地图时先预检 AddMinimapAtlas |

[mdst.check](../scripts/mdst/check.lua) 提供 `id(value, label)`、`string(value, label)`、`number(value, label, min, max)`、`type(value, expected, label)` 和 `list(value, label)`。通过时返回原值，失败时抛出带字段名的错误。数值边界可选且包含端点。数组必须从 1 连续编号。ID 由小写 ASCII 字母、数字和下划线组成，首位不能为数字。
