---
name: flintkit-debug
description: 排查和验收 FlintKit（mdst）模组或框架的声明失败、联机不同步、存档恢复与打包故障。适用于已有 FlintKit 代码、测试或日志，普通 DST 故障不触发。
---

# 定位 FlintKit 故障

确认出错副本的框架前缀、游戏构建、启用的示例、写法和分片。下列路径与命令相对对应版本的 FlintKit 根目录。独立包内将 `mdst` 换成实际的 `<项目名>_kit`。对照复现操作前后第一条相关报错，区分框架、示例业务和环境问题。

## 按症状缩小范围

- **无法加载或找不到模块**。检查实际 ZIP 内 `modmain.lua` 的 require、注入的框架文件名和导出文件是否成对。调试目录和独立包的模块名前缀不同。`tools/flint.py check` 只检查项目结构和 Lua 源文件，资源缺失另查图集、动画和声明。
- **未知字段、重复注册、依赖缺失**。在应用仍为 `open` 时执行 `require("mdst.audit").scan(app)`，按返回的声明序号查顶层拼写。用 `lua5.1 tools/api.lua action` 核对真实字段、安装入口和方法。嵌套校验看对应模块的 `prepare`。检查 `require("mdst.inspect")(app)` 的 `state`、`order`、`failure`，失败的应用需重新创建。参考 `docs/architecture.md`。
- **点击无效果或结算重复**。从 `examples/beacon` 的动作或面板入口定位实际使用的路径。核对动作可用性、两端状态图或 RPC 的方向、调用者和参数，观察主模拟端库存或数值变化。若长按反复换档，核对 `action.invalid_hold_action` 和服务端冷却，见 `docs/interaction.md`。
- **重连后面板陈旧**。对照 `docs/network.md` 与 `docs/ui.md`。检查同一实体的主模拟端值、客机 `state:get(name)` 和控件所属玩家。持久数值在控件建立时读取，也可使用 `state:watch(name, fn, true)`。事件字段不能立即读取。重建面板前调用原监听返回的停止函数，验证再次打开不会增加回调次数。
- **重启后进度丢失**。沿 `docs/persistence.md` 区分保存的数据、载入后的运行状态和重新写入的网络字段。核对版本、校验失败保护及旧档处理。用测试档复现，记录重启前后同一玩家或机器的值。独立地表和洞穴各成功一次不能证明跨分片交接正常。

## 复测与结论

按故障选套件，如 `lua5.1 tests/run.lua application builders`、`lua5.1 tests/run.lua network persistence ui` 或 `lua5.1 tests/run.lua interaction automation`。这是框架的离线测试，外部项目需要自己的复现用例。修复时覆盖正常路径和原故障，预检失败要断言没有注册副作用。

需要联机证据时，参照 `docs/acceptance.md` 的历史验证范围，为目标版本记录操作者和观察者各自看到的值。比如让 A 切换咔哒蒸汽社压料机档位，B 在产线运行后加入，比较双方首次悬停显示，再重连复查。分别列明已复现、已验证修复、尚未验证的环节，不把历史记录当成本轮结果。
