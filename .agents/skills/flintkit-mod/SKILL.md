---
name: flintkit-mod
description: 用 FlintKit（燧石工具箱、mdst 或由其生成的项目）新建、接入、扩展和打包 DST 模组，处理配置表、链式 API 和示例移植。仅用于明确采用 FlintKit 的项目或请求。
---

# 用 FlintKit 开发模组

先识别目标模组的 `modmain.lua`、实际框架版本和入口。下文路径与命令相对匹配版本的 FlintKit 源码根目录。只有已打包模组时，先看包内入口和适配器，缺少同版本工具时说明限制。不要把独立模组中的 `*_kit` 名称一律当成 FlintKit。

## 选择接入方式

- 新项目用 `python3 tools/flint.py new projects/pine_camp`，替换示例名。源码目录名决定框架前缀，项目代码使用 `require("pine_camp_kit")` 和 `require("pine_camp_kit.gameplay")`。框架在打包时注入，作者的 require 不会自动改写。
- 已用 `require("mdst")` 的模组沿用手工接入方式，保留现有入口和构建流程。仓库示例在 `examples/` 修改，用 `make release` 隔离打包。避免修改 `dist/` 下的生成副本。
- 先看 `docs/tools.md` 和相邻实现。配方从 `examples/workshop` 开始，机器与放置从 `examples/automation` 开始，面板和交互看 `examples/beacon`，世界生成看 `examples/expedition/modworldgenmain.lua`。

## 写声明

1. 在框架根目录执行 `lua5.1 tools/api.lua` 列模块，`lua5.1 tools/api.lua action` 查指定模块和对应测试。只知道字段或链式方法时用 `lua5.1 tools/api.lua --find add_ingredient` 反查。根据输出找到对应文档和源码，核实嵌套参数、回调签名和执行端。旧版本无此命令时查 `docs/api.md` 和实际适配器。区分配置字段与构建器方法，二者名称可能不同。
2. 每个入口环境共用一个应用。可选模块先安装，合并已有安装列表以避免重名。世界生成在 `modworldgenmain.lua` 独立声明。沿用项目写法。需要双写法时复用配置和回调，由 `api_style` 二选一注册。
3. 预制件、角色和放置预览用 `app:prefab_file("pine_camp_items")` 指定导出文件，在 `scripts/prefabs/pine_camp_items.lua` 返回 `require("pine_camp_kit").export("pine_camp_items")`。按项目替换名称。两端共用的网络字段放在 `common_postinit`，普通组件和结算放在主模拟端。
4. 构建器的 `:finish()` 返回应用。全部声明后，在应用仍为 `open` 时按需调用 `audit.check(app)`，最后调用 `app:finish()`。保持已发布的实体、网络和存档 ID 稳定。

## 多人玩法与存档

- 多人副本参考 `examples/vigil/scripts/fk_vigil/battle.lua`。服务端核对本局名单和 `run:is_current(session)`，延迟任务保存房间令牌。先解除整队占用，再分人结算。
- 需要补领时用 `kit.inventory:ledger(player, allowed)`。按角色维护连续序号，每次胜利只登记一次，重试只调用 `:retry()`。用 `kit.persistence:load_group` 同时恢复账本、胜场和其他控制器。详见 `docs/runtime.md` 与 `docs/persistence.md`。

## 随包资源

自带图集或动画时，按 `docs/tools.md` 与 `examples/automation/flint.assets.json` 检查文件、图标、bank、build 和实际播放的动作名。图标切片尺寸和装备替换符号帧范围参考 `examples/vigil/flint.assets.json`。动态拼接的资源路径可在项目根目录用 `flint.assets.json` 列出。原版资源无需列入，分离的动画和外观包可以只列入 `files`。美术源文件留在作者工程，发布包中核对实际编译产物。

## 验证交付

对脚手架项目执行 `python3 tools/flint.py check projects/pine_camp`，需要成品时执行 `python3 tools/flint.py pack projects/pine_camp`。检查 ZIP 顶层目录、框架前缀和预制件导出。语法检查不运行模组。修改框架或示例时，在仓库运行相关测试，例如 `lua5.1 tests/run.lua builders dual interaction`。报告实际执行的命令、产物和仍需实机确认的表现。
