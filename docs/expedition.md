# 星火远征 · 八个模块的可玩示例

[返回首页](../README.md) · [模组入口](../examples/expedition/modmain.lua) · [联动逻辑](../examples/expedition/scripts/fk_expedition/main.lua) · [自动化用例](../tests/expedition.lua)

## 开始试玩

1. 在仓库根目录执行 `make expedition`。把 `dist/fk_expedition/` 整个目录装进专服和客户端的 `mods/`，确认 `mods/fk_expedition/modinfo.lua` 存在。两端用同一份代码，专服 `modoverrides.lua` 启用 `fk_expedition`。
2. **新建一个独立的默认地表生存世界**，启用「FlintKit | 星火远征」。这张地图使用自定义地皮。不要直接在正式存档试装、卸载，旧世界也不会补生成星林。
3. 选择角色进入游戏。左上角的标题用于展开或收起面板。四行依次是商店与委托、职业与装备、遗迹状态、上一次操作结果。绿色条按战力加成 0 到 30 显示。按钮发送操作名，买卖另带服务端同步的交易序号以拒绝重复交易。花费、目标和伤害由主模拟端确定。

模组借用原版陨石地表、发条骑士和主教的外观。星砂、晶石和套装记在当前角色数据中，不占背包格，也不会改变原版武器的伤害。游戏内的传送和修炼按钮用于演示，移植到正式玩法时应另设解锁条件。

## 按模块试玩和验收

每行都能独立验证。交易、升级、接取和战斗的操作会修改当前测试角色的状态。核对下方完整流程的数字时请使用新角色。

| 模块与实现 | 怎么试 | 预期结果 |
| --- | --- | --- |
| [UI](ui.md) · [面板](../examples/expedition/scripts/fk_expedition/panel.lua) | 连续点两次标题，观察 13 个按钮和战力条 | 收起再展开，数据保留。幽灵不能操作 |
| [WorldGen](worldgen.md) · [地图](../examples/expedition/modworldgenmain.lua) | 在地表陆地站定，点击星林往返，再点一次 | 到达带花和月玻璃矿的星林，再返回出发地附近。骑乘、船上、忙碌或挑战中会拒绝 |
| [Economy](economy.md) · [城镇](../examples/expedition/scripts/fk_expedition/town.lua) | 买一份星砂再卖掉 | 初始 60 币，购买后 55，卖出后 57。个人库存上限 12，每 90 秒刷新 |
| [Equipment](equipment.md) · [成长](../examples/expedition/scripts/fk_expedition/growth.lua) | 穿脱套装，买两份星砂，各点一次强化和镶嵌 | 套装加 6 战力，每次消耗 1 星砂再加 2。剑可强化 3 次，最多 2 颗晶石，卸下再穿仍在 |
| [Profession](profession.md) · [成长](../examples/expedition/scripts/fk_expedition/growth.lua) | 先尝试转职，再修炼两次后转职 | 低等级拒绝。每次修炼加 5 经验，2 级可以转成守星者，等级上限 5 |
| [AI](ai.md) · [守卫](../examples/expedition/scripts/fk_expedition/ruins.lua) | 进入遗迹，先等约 4 秒，再攻击 | 蓝色警戒时朝向拥有者。金色防御时有 65% 护甲，约 1.25 秒后回到警戒 |
| [Dungeon](dungeon.md) · [双室](../examples/expedition/scripts/fk_expedition/ruins.lua) | 在地表开阔处进入，隔约 1 秒攻击一次 | 两室分别有 80、120 血的守卫。每室限时 45 秒。退出、死亡、离开半径 12 或超时会结束挑战并清理守卫 |
| [Quest](quest.md) · [城镇](../examples/expedition/scripts/fk_expedition/town.lua) | 接委托，再通关并点两次领奖 | 一次通关只能结算一次，奖励 20 币和最多 30 经验。再次接取要重新通关 |

两室是原地依次开启的个人挑战。其他玩家能看到守卫，无法代替拥有者提交攻击或拿走奖励。守卫只演示警戒和防御，不会主动伤害玩家。各动作有 0.2 秒服务端间隔，攻击另有 0.6 秒冷却。

## 一次完整验收

- 接委托 → 买砂两次 → 穿脱一次 → 强化 → 镶嵌 → 修炼两次 → 转职。此时应为 50 币、0 星砂、2 级守星者、战力加成 15。
- 星林往返 → 进入 → 立即攻击。首击命中警戒守卫时造成 47 伤害，剩余 33 血。在第一室存档，重载后点击进入，核对房间、余血和剩余时间。存档只保存进度，守卫和 AI 由房间重建。
- 站在原地继续攻击直到两室通关 → 领奖两次。预期 70 币、3 级、经验 15/20、战力加成 18。再次点击星林往返回到出发地。存档中途换角色会使用另一个角色的进度。
- 客户端额外检查中文字体、不同 HUD 缩放、按钮点击区域、收起时的游戏操作、守卫颜色、地皮与小地图、死亡复活和退出重连。专服日志与客户端日志均需检查 Lua 异常。

## 自动测试

```sh
lua5.1 tests/run.lua equipment profession quest economy
lua5.1 tests/run.lua ai dungeon worldgen ui
lua5.1 tests/run.lua expedition
make expedition
MDST_EXAMPLE=dist/fk_expedition lua5.1 tests/run.lua worldgen expedition
```

最后一条直接加载成品目录里的两个入口和预制件文件。测试使用模拟控件点击所有按钮，不检验真实渲染。`make check` 同时覆盖另外三个独立示例。

## 离线专服自检

仅用于空置、离线、关闭无人暂停的专用测试世界。脚本会创建临时角色，在星林中生成守卫，使用服务端 RPC 处理函数执行上述流程，并在退出时清理临时角色。请勿在正式世界执行。

在独立测试用的 `fk_expedition` 副本中，把 [tests/dst/expedition.lua](../tests/dst/expedition.lua) 复制为 `scripts/fk_expedition/probe.lua`。启动该副本的专服，等地表世界载入后在**专服控制台**执行一次：

```lua
require("fk_expedition.probe")(_G)
```

约 15 秒后日志应包含 `[Expedition] PASS`。出现 `FAIL` 时查看对应断言和游戏日志。脚本使用真实世界、实体、AI、计时与存档槽，在新实体上恢复快照，不负责客户端联网或磁盘重启。正常构建和 CI 附件不包含这个测试脚本。
