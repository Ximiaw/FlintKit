# 新建、检查与打包模组

[回到首页](../README.md) · [命令行源码](../tools/flint.py) · [集成测试](../tests/cli.py)

`flint.py` 使用 Python 3.9 以上的标准库。语法检查还需 `luac5.1`。游戏运行时只需 Lua 文件。下面的命令从框架仓库根目录运行。

```sh
python3 tools/flint.py new projects/pine_camp
python3 tools/flint.py check projects/pine_camp
python3 tools/flint.py pack projects/pine_camp
```

把 `dist/release/pine_camp.zip` 解压到 `mods/`，检查 `mods/pine_camp/modinfo.lua` 存在。客户端和专服使用同一份 ZIP。测试用绳索消耗两根树枝、一份草。配置中切换 API 写法，配方只会注册一次。`projects/` 下的是作者源码，按自己的版本管理方式保留。

## 源码布局

| 路径 | 用法 |
| --- | --- |
| `modinfo.lua` | 修改模组名、说明、作者、版本与选项 |
| `modmain.lua` | 保留单个应用和最终 `app:finish()`。这里用 `require("pine_camp_kit")` 取得框架 |
| `scripts/pine_camp/recipes.lua` | 两种声明共用配置、文案和 ID。可以按同样的结构拆出角色、物品或玩法文件 |
| `scripts/prefabs/` | 需要新建预制件时，自行添加文件并使用 `return require("pine_camp_kit").export("pine_camp_items")` |

项目目录名须以小写字母开头，仅包含小写字母、数字和下划线。请从一开始选用独有的英文目录名。若改名，需同步更新源文件中的模块路径。发布后的配方、实体和存档 ID 应保持稳定。

## 运行边界

- `new` 拒绝覆盖已有目录。`pack` 在检查通过后用同名 ZIP 替换上一次构建。可用 `--out dist/my_build` 选择产物目录。`check`、`pack`、`release` 支持 `--luac luac5.4`，默认读取 `LUAC` 或使用 `luac5.1`。
- `check` 校验入口文件、路径冲突、UTF-8 Lua 源码与语法。还会[检查随包资源和清单](#检查模组资源)。它不会运行作者代码，也不推断任意 Lua 表达式的运行结果。逻辑与联机仍需测试。
- 根目录打包 `modinfo.lua`、`modmain.lua`，以及可选的 `modworldgenmain.lua`、`modicon.tex`、`modicon.xml`、`mod.manifest`、`README.md`、`LICENSE`。框架许可单独保留，若项目已有 `LICENSE` 则命名为 `FlintKit-LICENSE`。
- 资源目录包括 `scripts anim images sound bigportraits fonts minimap languages shaders levels exported maps`。收录 `.lua .tex .xml .zip .fsb .fev .bank .po .ksh .json`。跳过隐藏项及其他根目录项，拒绝分发目录内的符号链接、大小写冲突和不支持的文件。打包前请检查自己的资源内容和使用授权。
- 框架代码打包时才注入。`pine_camp` 对应 `pine_camp_kit.lua` 和 `pine_camp_kit/`，在文档示例中把 `require("mdst.gameplay")` 相应写作 `require("pine_camp_kit.gameplay")`。模组自己的源文件不会被改写。已有手工接入的项目可继续使用原有构建方式。迁移到 CLI 时先在源码副本中移出旧框架并调整所有入口、预制件和组件引用。

## 检查模组资源

`check`、`pack`、`release` 在写包前校验项目文件。所有图集切片都应满足 `0 ≤ u1 < u2 ≤ 1` 且 `0 ≤ v1 < v2 ≤ 1`。缺少图集贴图、重复图标、坐标无效、KTEX 贴图层数据截断、动画包无法解压等问题都会报告路径。`anim/` 下的 ZIP 可以只含 `build.bin` 或 `anim.bin`。检查不会在磁盘上展开这些包。

仅检查现有文件无法发现整个动画包被误删。对于动态生成的路径、必需图标和动作，在项目根目录增加可选的 `flint.assets.json`。下面的片段可用于咔哒蒸汽社的一台设备，[完整清单](../examples/automation/flint.assets.json)覆盖七台。

```json
{
  "files": ["modicon.tex"],
  "atlases": {
    "images/fk_steam.xml": ["fk_steam_mill.tex"]
  },
  "animations": {
    "anim/fk_steam_mill.zip": {
      "bank": "fk_steam_mill",
      "build": "fk_steam_mill",
      "clips": ["idle", "work"]
    }
  }
}
```

- 三个区块均可省略。路径相对项目根目录，使用正斜线，区分大小写。清单只用于开发，不进入发布 ZIP。只列模组自带文件，省略游戏原版提供的资源。
- `files` 检查成品内的路径。`atlases` 的值是图集内的元素名，检查器还会从 XML 所在目录解析 `Texture` 的文件名。
- `animations` 的 `build`、`bank` 和 `clips` 组合适用于同一 ZIP 内的 BILD v6 和 ANIM v4。它会读取 build 名称、贴图引用、动作所属 bank 的标识和帧记录。其他版本可列入 `files`，只做基础检查。
- `pack` 校验失败时保留原有同名 ZIP。`release` 逐个检查并写入各个示例，某一包失败不会回滚已生成的其他包。

### 按用途检查切片与替换符号

[蛾灯守夜人的清单](../examples/vigil/flint.assets.json)对物品图标和封面分别指定尺寸，并检查手持武器和锅中料理的替换符号。下面仅保留藏昼杖与封面。

```json
{
  "atlases": {
    "images/fkv.xml": {"icons": ["fkv_staff.tex"], "size": [64, 64]},
    "modicon.xml": {"icons": ["modicon.tex"], "size": [128, 128]}
  },
  "animations": {
    "anim/fkv_staff.zip": {
      "build": "fkv_staff",
      "bank": "fkv_staff",
      "clips": ["idle"],
      "symbols": {"swap_object": [0, 32]}
    }
  }
}
```

- `size` 按宽、高指定像素数。图集须引用一张 KTEX，检查器将 UV 跨度乘以首层宽高，允许 0.001 像素的舍入误差。尺寸仅约束 `icons` 中列出的切片，其他图标仍检查坐标和重名。
- `symbols` 以符号名为键，值是从零起算的帧区间，包含起点、排除终点。`[0, 32]` 要求第 0 至 31 帧都有顶点数据。一条持续 32 帧的记录也可以通过。检查器按 BILD 中的标识匹配符号，检查覆盖空缺和顶点越界。只含外观的 ZIP 可以单独指定 `build` 和 `symbols`，省略 `bank` 和 `clips`。
- 这些数值来自示例自身的资源约定。其他装备请按实际动作所需范围填写，并在游戏中复查手持、移动和重连后的显示。静态检查无法判断锚点、画面、音效及运行时替换调用是否正确。

## 对照客户端与专服日志

```sh
python3 tools/flint.py logs --mod fk_automation client_log.txt Master/server_log.txt Caves/server_log.txt
python3 tools/flint.py logs --json --mod fk_automation client_log.txt
python3 tools/flint.py logs --mod fk_vigil --project examples/vigil client_log.txt Master/server_log.txt
```

仅需 Python。参数按顺序指向本机已有日志，`--mod` 使用实际目录名，省略时统计所有加载记录。逐文件报告 DST 构建号、模组加载记录数，以及各类事件的次数、首个行号和时间。加载记录数包含重载，不能直接当成独立玩家数或成功运行次数。

默认文本和 `--json` 摘要按参数顺序标识文件，不包含聊天、玩家名、命令正文或原始错误行。JSON 的 `logs` 数组中每项含 `versions`、`loads`、`events`、`issues` 和 `contexts`。`mixed_versions` 表示是否发现多个构建版本。

`events` 保留全部事件计数。`contexts` 将告警按事件和来源线索分组，记录每组总数 `count` 和最先出现的 8 个行号 `lines`。例如 `contexts.asset.base_bank.lines` 可用于回查原版动画提示。指定 `--mod` 仍会报告其他模组和未知来源的告警。

| 来源线索 | 判据 |
| --- | --- |
| `target_path`、`other_path`、`mod_path` | 告警行包含 `mods/目录名/`，按完整目录名区分指定模组和其他模组。未指定 `--mod` 时用 `mod_path` |
| `target_tag` | 示例的 `[fk_…]` 前缀与指定模组目录一致，检查组合读档拒绝或发奖异常。带明确路径的日志优先按路径归类 |
| `manifest` | 用 `--project` 提供含 `flint.assets.json` 的源码目录。告警中的 bank、build 或图集与文件路径须匹配清单中对应类别的完整名称 |
| `base_bank` | 识别到本仓库实测遇到的原版动画库 `ghost`、`wilson`。与清单声明冲突时归为未知 |
| `console` | Lua 错误带标准输入或控制台标记，或紧随控制台输入行。明确的模组路径优先 |
| `unknown` | 缺少可靠线索。单独出现的 `attempt to call a nil value` 也会计入 Lua 错误，缺少上下文时保留为未知 |

| 退出码 | 含义 |
| --- | --- |
| `0` | 在提供的日志范围里没有发现下列问题。世界生成重试、迁移和关服标记单独计数 |
| `1` | 缺少构建号或指定模组加载记录、版本不一致，或识别到 Lua 异常、调用栈、存档保护、奖励交付异常、资源加载错误或世界生成失败 |
| `2` | 参数或文件读取失败 |

来源线索用于定位原始日志。模组代码也可能触发原版动画提示，控制台输入后也可能出现无关错误，需结合调用栈和复现步骤确认原因。检查按常见 DST 日志格式匹配，无法检测所有原生崩溃或证明日志完整。关服仍需核对进程退出码。分片迁移还要比对目标分片上的角色和物品。参见[咔哒蒸汽社跨分片验收](automation-acceptance.md)。

## 发布框架示例

`make release` 直接从仓库源文件构建八个单独 ZIP，位于 `dist/release/`。每个包都有自己的框架模块路径，避免不同版本在同一 Lua 虚拟机里抢用 `package.loaded.mdst`。它们仍共享游戏自身的注册表，游戏实体、动作、配方、组件与网络命名仍需区分。请勿同时启用两份档案馆 Boss。

`make beacon` 等原有目标仍生成与教程路径一致的普通目录，适合对照源码调试。分发时优先用独立 ZIP。`make test-tools` 会在临时目录检验重复构建、损坏源码、符号链接、两个脚手架项目共存，以及八个 ZIP 解压后的两种 API。CI 的 `FlintKit-Demos` 附件包含八个 ZIP，先解开外层，再按需解压模组。

## 本地 API 查询

在 FlintKit 根目录用 Lua 5.1 或 5.4 查询，不需要启动游戏或先生成 LuaLS 文件。

```sh
lua5.1 tools/api.lua
lua5.1 tools/api.lua action
lua5.1 tools/api.lua worldgen
lua5.1 tools/api.lua --find invalid_hold_action
```

`--find` 按不区分 ASCII 大小写的普通子串反查模块名、配置字段和链式方法，返回命中项、对应文档与测试文件，未命中返回非零退出码。无参数时列出模块、安装方式及参考文档。给定一个准确的模块名时，显示入口文件、注册优先级、安装示例、配置表顶层字段、链式方法、文档、实现路径与建议运行的回归测试。未知模块或多余参数会返回非零退出码。命令和 LuaLS 生成器共用[模块目录](../tools/catalog.lua)，读取当前检出的框架版本，不加载待开发的模组，也不执行游戏注册。

例如 `action` 属于 `mdst.gameplay`，配置字段 `invalid_hold_action` 对应 `:set_invalid_hold_action(true)`。`worldgen` 则在 `modworldgenmain.lua` 的应用上单独安装。输出按手工接入的 `mdst` 路径展示，脚手架项目应替换为自己的框架前缀。已安装的模块无需重复安装。

给 AI 排查旧版独立包时，同时提供对应的源码版本与模组入口。查询结果只覆盖框架自带模块，嵌套配置、回调签名和自定义 `app:use` 扩展需查看对应实现。项目级 Skill 的入口见[AI 辅助开发](../README.md#ai-辅助开发)。

## 配置字段检查

脚手架在 `app:finish()` 之前调用 `require("pine_camp_kit.audit").check(app)`。手工安装的模组可以在应用仍处于 `open` 状态时加入下列代码。

```lua
local audit = require("mdst.audit")
local issues = audit.scan(app)
for _, message in ipairs(issues) do print(message) end
```

`scan` 按原声明顺序返回诊断数组。默认检查顶层字段、[副本](dungeon.md)的房间、[对话](social.md)的节点和选项，以及 [RPC](modules.md#服务端-rpc-入参约束) 的参数。字段名漏写、多写、写错一个字符或调换相邻两个字符时，若只有一个候选就提示可能的拼写。两种声明写法使用相同的路径。

```text
dungeon[2].rooms[1].tikk: unknown field (did you mean tick?)
dialogue[3].nodes.ask.options[2].whne: unknown field (did you mean when?)
rpc[4].params[1].maax: unknown field (did you mean max?)
```

首个下标是该声明在整个应用中的序号。要在发现问题时中止，可在 `app:finish()` 前调用 `audit.check(app)`。检查通过时返回原应用，失败时一次报出全部未知字段，应用仍为 `open`。检查器不会修改配置或调用注册函数。仅调用 `app:finish()` 不会启用字段审计。业务取值、类型、重名和依赖仍由各模块的 `prepare` 检查。

自定义适配器默认从 `methods.set_xxx` 推导 `xxx`。复杂映射可以指定 `config_fields = "id items tags"`，并按需声明[嵌套规则](architecture.md#为扩展声明嵌套字段)。未标记的子表可以携带自定义数据。`config_fields = false` 或没有任何可推导字段的模块会跳过检查。`audit.fields(adapter)` 返回允许的顶层字段集合副本或 nil。

如果项目在房间等结构里附加了业务键，可以先用 `audit.scan(app)` 收集提示，或用 `audit.check(app, { nested = false })` 仅检查顶层。`scan` 接受相同选项。

## 编辑器补全

1. 手工接入框架的项目运行 `make hints`。用脚手架创建的 `pine_camp` 运行 `make hints KIT=pine_camp_kit`。输出分别是 `dist/luals/mdst.lua` 或 `dist/luals/pine_camp_kit.lua`。
2. 将对应文件所在目录加入 LuaLS 的 `workspace.library`。例如当编辑器打开 `projects/pine_camp/` 时，在该项目的 `.luarc.json` 中按相对位置合并以下设置。请避免用此文件覆盖游戏运行时的 `mdst.lua`。
3. 在 `modmain.lua` 输入 `app:` 查看模块。将应用传入另一个文件的函数时，可在函数前标注 `---@param app FlintKit_pine_camp_kit_App`，普通入口使用 `FlintKit_mdst_App`。脚手架的配方文件已添加标注。

```json
{
  "runtime.version": "Lua 5.1",
  "workspace.library": ["../../dist/luals"]
}
```

[生成器](../tools/hints.lua)从实际适配器读取 34 个模块的构建器和顶层字段。LuaLS 3.19.4 实测能提示 `app:skill():new():set_id("spark"):` 的下一步方法，也能在 `app:add("skill", { … })` 和 `app:add_many("party", {{ … }})` 中提示相应字段。候选包含可选模块，使用前仍需安装。字段类型保留为 `any`，不检查嵌套配置、游戏对象类型或业务回调签名。升级后重新生成即可。
