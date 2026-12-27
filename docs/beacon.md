# 烽火驿站 · 从右键到结算

[入口](../examples/beacon/modmain.lua) · [动作](interaction.md) · [对话与小队](social.md) · [交易与账本](runtime.md) · [界面](ui.md)

运行 `make beacon`，把 `dist/fk_beacon/` 放入专服和客户端的 `mods/`，在测试存档启用「FlintKit | 烽火驿站」。没有其他模组依赖。配置「示例 API 写法」可选配置表或链式，专服设置见 [API 对照](api.md)。

1. 收集七根树枝。在制作栏搜索「烽火驿站」，用两根造一座橙色路牌。拿着工具时可能优先显示其他动作，先空手靠近。
2. 右键「问询」，点击「树枝 ×1 换燧石 ×1」。需要一根树枝和放入燧石的空间。原料不足会提示。完成五次后得到五块燧石，驿站声望为 7。账本属于建筑，拆掉后清空。
3. 点击「召集旅伴」创建小队。队长可以邀请 10 个世界单位以内最近的空闲旅人。受邀者在 20 秒内打开任一驿站的旅伴菜单接受。小队最多四人。第二页可返回驿站。
4. 左上角锤子图标可重新展开面板。收起不会重置会话。30 秒不操作会超时，再次右键可以重新问询。与远征、训练场一起启用时，书本、双剑和锤子互斥展开。

## 代码路线

| 文件 | 对应机制 |
| --- | --- |
| [station.lua](../examples/beacon/scripts/fk_beacon/station.lua) | 配方、落点预览和可锤毁建筑。借用游戏中的路牌动画 |
| [interaction.lua](../examples/beacon/scripts/fk_beacon/interaction.lua) | 两端收集右键动作，绑定玩家及预测状态图。主模拟端确认后生成烟尘 |
| [social.lua](../examples/beacon/scripts/fk_beacon/social.lua) | 通过同一网络字符串同步版本、文字和选项。文案为固定单行短句，不能包含换行。普通网络字段对能看见实体的客户端可见，请勿传私密数据 |
| [panel.lua](../examples/beacon/scripts/fk_beacon/panel.lua) | 版本改变时唤起列表，选择发送序号与版本。服务端对每个玩家限制调用间隔为 0.15 秒 |
| [runtime.lua](../examples/beacon/scripts/fk_beacon/runtime.lua) | 校验并交付物品，事件通知账本。成交数和每五笔的里程碑共同贡献声望，最高 100 |
| [账本组件](../examples/beacon/scripts/components/fk_beacon_ledger.lua)与[副本](../examples/beacon/scripts/components/fk_beacon_ledger_replica.lua) | 只保存成交数。读档重算声望，达到 7 后通过标签向副本提供 `IsTrusted()` |

## 验证范围

新版的跨系统组队、队长交接和重连结果见[双客户端验收记录](acceptance.md)。以下记录来自较早的单客户端测试。

`lua5.1 tests/run.lua beacon interaction social runtime ui dual` 覆盖模拟主客端、错序、越距、满包和双写法。成品包用 `make check` 验收。

另在隔离的本机专服和 1280×720 虚拟桌面客户端验证了下面的路径。专服直接生成驿站和测试材料，未用鼠标逐步验证制作和锤毁。

- 链式入口右键问询，空背包被拒绝。6 根树枝交易 5 次后剩 1 根树枝和 5 块燧石。账本为 5，信任标签生效。
- 保存关服，切换配置表入口后重连。账本恢复为 5、声望 7。再次交易得到第 6 块燧石，声望 8。临时小队未保留。
- 三个面板切换、训练召唤和蓄力、远征接取委托、驿站翻页均可操作。组队时由专服额外生成一个角色发邀请，客户端点击接受，显示 2 人。移除邀请人后，客户端角色成为队长。未使用第二个真实客户端。

另用 `make release` 产出的六个独立 ZIP 和脚手架生成的一个新项目共同启动专服并连接客户端。关闭遗迹回响重复的 Boss 后，三组 HUD 和原有存档正常加载，账本保留 6 次交易。通过专服的 `builder:DoBuild` 验证了脚手架绳索和新驿站的制作，通过 `workable:WorkedBy` 验证了拆除。打开菜单后把人物移出范围再提交，服务器拒绝交易，材料和账本都没有改变。
