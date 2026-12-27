# UI · 玩家面板

[框架源码](../scripts/mdst/ui.lua) · [十三个按钮的完整示例](../examples/expedition/scripts/fk_expedition/panel.lua) · [网络字段](network.md) · [跨端消息](modules.md#跨端消息)

在 `modmain.lua` 注册一个显示当前角色名称和生命比例的面板。点击标题收起或展开，点击“收起”也可关闭正文。生命值直接读取玩家已有的 replica。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.adventure")(app, { "ui" })
app:add("ui", {
    id = "garden", title = "庭院", width = 260, x = 244, y = -48,
    rows = { function(p) return p:GetDisplayName() end },
    meter = function(p)
        local hp = p.replica and p.replica.health
        return hp and hp:GetPercent() or 0, 1
    end,
    actions = {{
        id = "fold", label = "收起",
        click = function(_, panel) panel:set_open(false) end,
    }},
})
app:finish()
-- 在拥有 controls 的回调中，可用 kit.ui:find(controls, "garden") 访问面板。
```

## 配置与生命周期

| 字段 | 约定 |
| --- | --- |
| `id`、`title` | 模组内的唯一标识和非空标题。每个面板至少有一行、一个操作或一个进度条 |
| `x`、`y`、`width` | 相对 `topleft_root` 的标题中心和面板宽度。默认 295、−46、382，宽度至少 120。多个面板要自行错开 |
| `open`、`interval` | 默认展开，每 0.25 秒刷新，最短间隔 0.05 秒。收起时跳过数据读取 |
| `rows` | 按顺序执行 `fn(owner)`。返回文本或数字，nil 清空。每行高 26，长文案请主动拆行 |
| `meter` | `fn(owner)` 返回当前值、上限。上限非正时留空，比例限制在 0 到 1 |
| `columns`、`actions` | 默认每行 3 列，可设 1 至 8。每项提供唯一 `id`、`label`、`click(owner, panel)`，可选 `enabled(owner)`。末行只剩一个操作时占满整行 |

`kit.ui:find(controls, id)` 在 HUD 建好后返回该实例。`panel:refresh()` 立即更新，`panel:toggle()` 切换，`panel:press(id)` 重新判断启用条件后执行本地点击，成功分派返回 true。`panel:destroy()` 移除控件，HUD 销毁也会取消刷新任务。重连或更换角色时应重新查找面板。

面板通过 `AddClassPostConstruct("widgets/controls", ...)` 安装。只有创建 HUD 才加载 DST 的 `widgets/widget`、`image`、`text` 和 `textbutton`。专服无须构建任何控件。业务操作通过 RPC 发给服务端，不能依赖按钮禁用来校验权限。参照 [示例的服务端守卫](../examples/expedition/scripts/fk_expedition/main.lua)。

运行 `lua5.1 tests/run.lua ui expedition` 可检查延迟加载、数值边界、绑定、清理及按钮参数。实际字体、分辨率缩放和鼠标命中范围需要游戏客户端确认。
