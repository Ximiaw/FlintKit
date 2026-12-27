# FlintKit 维护指南

适用于本仓库。面向用户的说明和参考文档以简体中文为主。运行时目标是 DST 的 Lua 5.1，另用 Lua 5.4 检查兼容性。

## 开始修改

- 先读 [README](README.md)、[架构与扩展](docs/architecture.md) 和对应模块的参考文档。检查 `git status -sb`，保留工作区里已有的改动。
- `scripts/mdst.lua` 管理应用和构建器，`scripts/mdst/context.lua` 负责游戏环境，`bundle.lua` 负责预制件交接。领域逻辑留在各模块内。声明预制件、角色或放置预览时，使用 `app:prefab_file(id)` 和同名导出文件。
- `examples/workshop/`、`examples/relics/` 和 `examples/training/` 分别是彩石工坊、遗迹回响与共鸣训练场的源文件。后两者的实机验证使用独立测试存档，见[遗迹回响](docs/relics.md)和[共鸣训练场](docs/training.md)。`dist/` 由 Make 生成，直接改动生成目录不会进入版本库。

## 约定

- Lua 文件使用 UTF-8、4 个空格、局部变量和明确返回值。运行时不引入外部 Lua 依赖，不使用 Lua 5.2 以上专属语法。
- 配置写入构建器的 `self.config`，修改嵌套模板前先复制对应表。不要给调用者的配置挂元表，也不要用 `or true` 覆盖显式的 false。
- 通过上下文取得 DST API。可选用 `ctx:get`，必需值用 `ctx:need`，可调用对象用 `ctx:api`。避免在模块顶层缓存环境、世界、角色或可变声明。
- 预检处理字段、依赖和重名，返回注册闭包。模块间有顺序依赖时记录优先级。添加新领域模块时优先验证 `app:use` 扩展方式。
- 两端共用的初始化先于 `SetPristine`。普通服务端组件和游戏状态修改放在主模拟端。RPC 处理函数验证调用者和参数。
- 不复制游戏脚本或美术资源进仓库。参考引擎行为时记录接口出处和需要进游戏验证的部分。

## 验证与交付

- 新测试写在 `tests/`，使用 `tests.test`，新套件加入 `tests/run.lua`。回归修复同时覆盖正常和失败路径。联机改动需覆盖两端，注册改动要验证预检失败时的副作用。
- 可用 `lua5.1 tests/run.lua application modules` 快速检查对应套件。提交前在根目录运行 `make check` 和 `make check LUA=lua5.4 LUAC=luac5.4`，并执行 `git diff --check`。工具缺失或未运行真实游戏时，在交付说明中标明验证边界。
- 新接口同步更新中文文档和示例，行为变化写到 [迁移说明](docs/migration.md)。README 的入门示例及架构文档的扩展示例由测试直接执行。
- 使用聚焦的 Git 提交。远程推送仅通过 Git 完成，保持历史可追溯。分发框架和示例时保留 MIT 许可。

## 两种声明写法

- 八个示例都用 `api_style` 切换链式与配置表，只注册一次。业务回调和复杂配置在两条路径之间共享。`examples/archive/` 使用 `examples/relics/` 的长蜈代码。
- 模块新增字段时同步检查 `adapter.methods`、[API 对照](docs/api.md)和对应示例。运行 `lua5.1 tests/run.lua builders dual` 比对两种入口，`make check` 会在两种模式下分别加载八个成品包。

## 冒险示例

- `scripts/mdst/adventure.lua` 按需安装七个运行时模块。`worldgen` 在独立的 `modworldgenmain.lua` 应用注册。客户端只读取网络字段，服务端从玩家状态推导目标、花费和奖励。
- `make expedition` 构建星火远征。可用 `lua5.1 tests/run.lua ui worldgen expedition` 快速验证入口。修改业务时同步运行对应套件。离线专服自检参照 [演示指南](docs/expedition.md)，测试脚本仅放在隔离副本中，勿打入发布包。

## 交互和联机验证

- `scripts/mdst/gameplay.lua` 安装九个交互与运行时模块。`examples/beacon/` 同时使用三个安装器。运行 `make beacon` 和 `lua5.1 tests/run.lua interaction runtime social beacon ui dual` 检查。实际玩家路径见[烽火驿站](docs/beacon.md)。
- 远征、训练场和驿站共用 HUD 的 `flintkit` 组。列表提交需验证所属玩家和版本，服务端根据会话重验目标。改动界面时检查所有同组入口的间距、收起、重连和卸载。

## 多人副本与存档

- 副本以 `run.session` 标识整局，以 `run.ticket` 标识房间。多人奖励要先解除占用，再由每名角色的奖励账本发放。不要重放整队通关回调。
- 多控制器使用 `load_group`，把可能拒绝的检查放进无副作用的 `prepare_load`。改动后执行 `lua5.1 tests/run.lua dungeon runtime persistence vigil training expedition`。故障注入使用独立测试服和测试存档，`tests/dst/vigil.lua` 仅在空服执行，见[验收记录](docs/vigil-acceptance.md)。
- 新增封闭的嵌套声明字段时同步适配器的 `nested_fields` 和 `tests/catalog.lua`。勿把作者的自由数据表列为封闭结构。

## 命令行工具

- `tools/flint.py` 只依赖 Python 标准库。`make test-tools` 从源码生成命名隔离的八个 ZIP，解压后双模式验收，同时测试脚手架。使用 `python3 -B` 可避免生成字节码缓存。
- 为保证框架内和仓库示例的模块路径可以在发布包中被隔离，引用框架时使用 `require("mdst")` 或 `require("mdst.xxx")` 格式。脚手架生成的作者项目已使用独有前缀，工具不会改写作者代码。
- 用 `lua5.1 tools/api.lua 模块名` 核对当前字段和安装方式。新增模块时同步更新 `tools/catalog.lua` 的覆盖检查和文档映射，运行 `lua5.1 tests/run.lua catalog`。配置表顶层字段和 `set_` 后缀不一致时在适配器提供 `config_fields`。所有示例的两种入口都经过 `mdst.audit`，编辑器元数据与字段检查共用相同的配置字段来源。
