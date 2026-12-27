# UI · 玩家面板

[框架源码](../scripts/mdst/ui.lua) · [分页面板示例](../examples/expedition/scripts/fk_expedition/panel.lua) · [网络字段](network.md) · [跨端消息](modules.md#跨端消息)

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

## 使用游戏原生样式的手册

默认用原版卷边窗口与标准按钮。设置 `icon` 后，标题入口改为一个 HUD 物品格，图标名来自 `images/hud.xml`。下面的手册默认收起，可以在左上角打开。实际窗口边框和顶部装饰会超出正文，需要留出空间。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.adventure")(app, { "ui" })
app:add("ui", {
    id = "manual", title = "旅行手册", x = 374, y = -45,
    width = 354, open = false, icon = "tab_book.tex",
    pages = {
        {
            id = "camp", title = "营地", icon = "tab_build.tex",
            rows = { function(p) return p:GetDisplayName() end },
            actions = { {
                id = "next", label = "查看行装",
                click = function(_, panel) panel:select("bag") end,
            } },
        },
        {
            id = "bag", title = "行装", icon = "tab_gemology.tex",
            rows = { function() return "带上火把，天黑前出发。" end },
        },
    },
})
app:finish()
```

`pages` 接受 1 至 4 个页面，按声明顺序排列。每页提供 `id`、`title`，可覆盖 `columns`，可添加图标。将 `rows`、`meter`、`actions` 放在各页内部。页面 ID 和操作 ID 分别在整个面板内唯一。同一个面板不能同时使用顶层内容和分页内容。

`panel:select(id)` 切换页面，目标不存在或面板已销毁时返回 false。`panel.current.id` 是当前页。收起后再打开保留页签。只有当前页执行刷新，隐藏页的操作也不能通过 `press` 分派。切换和收起都保留各按钮控件。长标题请用短词，页签图标推荐配两个汉字。窗口内部使用 DST 的 `widgets/redux/templates`、`widgets/nineslice` 与 HUD 图集；布局见 [ui_native.lua](../scripts/mdst/ui_native.lua)。

## 配置与生命周期

| 字段 | 约定 |
| --- | --- |
| `id`、`title` | 模组内的唯一标识和非空标题。每个面板至少有一行、一个操作或一个进度条 |
| `x`、`y`、`width` | 相对 `topleft_root` 的锚点和正文宽度。默认 295、−46、382，宽度至少 120。多个面板要自行错开 |
| `open`、`interval` | 默认展开，每 0.25 秒刷新，最短间隔 0.05 秒。收起时跳过数据读取 |
| `rows` | 按顺序执行 `fn(owner, panel)`。返回文本或数字，nil 清空。每行高 28，长文案请主动拆行 |
| `meter` | `fn(owner)` 返回当前值、上限。上限非正时留空，比例限制在 0 到 1 |
| `columns`、`actions` | 默认每行 3 列，可设 1 至 8。每项提供唯一 `id`、`label`、`click(owner, panel)`，可选 `enabled(owner)`。末行等分剩余空间。标签也可用 `label(owner)` 返回非空文本 |

`kit.ui:find(controls, id)` 在 HUD 建好后返回该实例。`panel:refresh()` 立即更新，`panel:toggle()` 切换，`panel:press(id)` 重新判断启用条件后执行本地点击，成功分派返回 true。`panel:destroy()` 移除控件，HUD 销毁也会取消刷新任务。重连或更换角色时应重新查找面板。

面板通过 `AddClassPostConstruct("widgets/controls", ...)` 安装。只有创建 HUD 才加载 DST 的 `widgets/widget`、`image`、`text`、`textbutton`、`imagebutton` 和原版模板。专服无须构建任何控件。业务操作通过 RPC 发给服务端，不能依赖按钮禁用来校验权限。参照 [示例的服务端守卫](../examples/expedition/scripts/fk_expedition/main.lua)。

运行 `lua5.1 tests/run.lua ui expedition` 可检查延迟加载、数值边界、绑定、清理及按钮参数。实际字体、分辨率缩放和鼠标命中范围需要游戏客户端确认。
