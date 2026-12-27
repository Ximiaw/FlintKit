# UI · 玩家面板、选项与确认

[框架源码](../scripts/mdst/ui.lua) · [分页面板示例](../examples/expedition/scripts/fk_expedition/panel.lua) · [驿站对话](../examples/beacon/scripts/fk_beacon/panel.lua) · [网络字段](network.md) · [跨端消息](modules.md#跨端消息)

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

`pages` 接受 1 至 4 个页面，按声明顺序排列。每页提供 `id`、`title`，可覆盖 `columns`，可添加图标。将 `rows`、`meter`、`list`、`actions` 放在各页内部。页面 ID 和操作 ID 分别在整个面板内唯一。同一个面板不能同时使用顶层内容和分页内容。

`panel:select(id)` 切换页面，目标不存在或面板已销毁时返回 false。`panel.current.id` 是当前页。收起后再打开保留页签。只有当前页执行刷新，隐藏页的操作也不能通过 `press` 分派。切换和收起都保留各按钮控件。长标题请用短词，页签图标推荐配两个汉字。窗口内部使用 DST 的 `widgets/redux/templates`、`widgets/nineslice` 与 HUD 图集；布局见 [ui_native.lua](../scripts/mdst/ui_native.lua)。

## 动态列表

下面的菜单允许从三个选项中选择一个。每页显示两项，悬停显示说明，选择后需要再次确认。本例只在本地记录玩家的选择，可用于偏好设置。联网对话请参考[烽火驿站](../examples/beacon/scripts/fk_beacon/panel.lua)，由主模拟端验证选择。

```lua
local app = require("mdst").new(env)
local kit = require("mdst.adventure")(app, { "ui" })

local choices = {
    { id = "day", label = "白天", hint = "清晨出发" },
    { id = "dusk", label = "黄昏", hint = "结伴赶路" },
    { id = "night", label = "夜晚", enabled = false },
}
local list = {
    size = 2, empty = "请稍候",
    items = function() return choices end,
    confirm = function(_, item) return "确定在" .. item.label .. "出发？" end,
    choose = function(_, item, _, panel) panel.departure = item.label end,
}
local function status(_, panel)
    return "出发时间 · " .. (panel.departure or "待选择")
end

app:add("ui", {
    id = "departure", title = "出发计划", group = "garden",
    rows = { status }, list = list, open = false,
})
app:finish()
return kit
```

上例的 `app:add` 可以换成下面一段。两个入口共用 `status` 与 `list`。

```lua
app:ui():new():set_id("departure"):set_title("出发计划"):set_group("garden")
    :add_row(status):set_list(list):set_open(false):finish()
```

| 列表字段 | 约定 |
| --- | --- |
| `items(owner, panel)` | 必填。返回密集数组，可额外返回数字或非空字符串作为修订号。每项需要唯一的数字或非空字符串 `id`、非空文本 `label`。可选布尔值 `enabled` 和提示文本 `hint` |
| `choose(owner, item, index, panel, revision)` | 必填。确认后收到最新条目、从 1 开始的绝对序号和本次修订号。此时 `panel:selection()` 已更新 |
| `size`、`empty` | 每页显示 1 至 10 项，默认 4。空列表默认显示“暂无内容” |
| `confirm` | 可选。非空确认文本，或返回该文本的 `fn(owner, item, index, panel)` |

- `panel:pagination()` 返回当前页、总页数、条目数。首次渲染前或当前页签没有列表时返回空值。空列表算 1 页。
- `panel:paginate(page)` 切换到指定列表页。页号无效、面板不可操作或数据变化导致目标页消失时返回 false。页签切换另用 `panel:select(id)`。
- `panel:choose(index)` 只接受当前列表页中可见且可用的**绝对序号**。它会重新读取条目，拒绝版本、ID 或文本已改变的旧选择。返回 true 表示已分派或正在等待确认。
- `panel:selection()` 返回当前页签最后一次有效选择的 ID 和绝对序号。列表重排后按 ID 追踪，条目删除后清空。修订号改变时回到第一页并清空选择。对话和交易应使用服务端的修订号，任何影响选项含义的变化都要换号。
- 每页复用相同的按钮。单页签且条目不足一页时窗框自动收紧。需要翻页时保留翻页按钮的位置。列表数据会在刷新、选择和确认时读取，回调应无副作用。大量条目建议按事件更新缓存并返回当前快照。

## 布局与数据刷新

| 字段 | 约定 |
| --- | --- |
| `id`、`title` | 应用内唯一标识和非空标题。每页至少提供一行、一个操作、一个列表或一个进度条 |
| `anchor`、`x`、`y` | 锚点可选 `topleft`、`top`、`topright`，默认左上。三个锚点的默认 x 分别为 295、0、−295，默认 y 为 −46。坐标相对 HUD 锚点，向右、向上为正 |
| `width`、`scale` | 默认宽度 382，至少 120。整体缩放 0.5 至 2，默认 1。使用列表、图标页签或多列操作时建议宽度至少 300，长文本需自行拆行 |
| `group` | 可选小写 ID。同一 HUD、同一组只展开一个面板。相同锚点的同组入口发生重叠时自动向一侧排开，窗口正文仍保留配置位置。不同应用约定同名组时也会协调。省略时独立显示 |
| `open`、`interval` | 默认展开，每 0.25 秒刷新，最短间隔 0.05 秒。传 `false` 给 `interval` 可禁用定时刷新。显示、切页和点击仍会刷新 |
| `events` | 监听 HUD 所属玩家的游戏事件名数组，例如 `{ "garden_changed" }`。事件到达时立即刷新。链式入口为 `:add_event("garden_changed")`。可配合 `interval = false` 只监听变化 |
| `wake(owner, panel)` | 返回非空字符串或数字作为唤起标识，也可返回 nil。首次出现非空标识或标识变化时自动展开。手动收起后同一标识不会抢占屏幕。返回 nil 会重置标识，保留当前展开状态 |
| `rows` | 顺序执行 `fn(owner, panel)`，返回文本或数字，nil 清空。每行高 28 |
| `meter` | `fn(owner)` 返回当前值、上限。上限非正时留空，比例限制在 0 到 1 |
| `columns`、`actions` | 默认每行 3 列，可设 1 至 8。每项提供唯一 `id`、`label`、`click(owner, panel)`，可选 `enabled(owner, panel)`。末行等分剩余空间 |
| `actions[i].hint`、`actions[i].confirm` | 悬停提示和确认文本。与 `label` 一样支持非空字符串或返回非空字符串的 `fn(owner, panel)`。请用短句，提示与确认文本超长时会截断 |

轮询和事件均通过 `panel:refresh()`。收起后只读取 `wake`，其余数据在展开时读取。使用 `interval = false` 时，请确保 HUD 创建时已有有效主人，否则需要在主人就绪时主动调用 `panel:refresh()` 建立监听。回调只读数据，避免在刷新中调用会再次刷新的操作。

## 确认与生命周期

`kit.ui:find(controls, id)` 获取本地 HUD 实例。用 `panel:set_open(true)` 展开，`panel:toggle()` 切换，`panel:press(id)` 尝试触发当前页操作。点击时重新判断启用条件，返回 true 表示成功分派或进入确认。确认期间屏蔽正文，点击“确认”或“取消”分别调用 `panel:confirm(true)` 或 `panel:confirm(false)`。提交前会重新检查玩家、选项和提示文字。收起、切换页签、主人变化和销毁面板都会撤销待确认操作。

`panel:destroy()` 移除控件，取消刷新任务和玩家事件监听，并释放同组入口位置。HUD 自身销毁也会清理。重连或更换角色时应重新查找面板。面板临时字段，例如上例中的 `departure`，随控件释放。需要跨会话保存的选择请交给[存档模块](persistence.md)。

面板通过 `AddClassPostConstruct("widgets/controls", ...)` 安装。只有创建 HUD 才加载原版控件。布局使用游戏脚本 `widgets/controls.lua` 的顶部锚点、`widgets/redux/templates.lua` 的原生窗口与按钮、`widgets/nineslice.lua` 的尺寸接口及 `widgets/widget.lua` 的焦点回调。业务操作通过 [RPC](modules.md#跨端消息) 发给服务端，仍需在服务端校验权限和费用。可对照[驿站服务端](../examples/beacon/scripts/fk_beacon/social.lua)与[远征服务端](../examples/expedition/scripts/fk_expedition/main.lua)。

运行 `lua5.1 tests/run.lua ui expedition` 检查声明预检、列表翻页、过期选择、二次确认、同组互斥、事件清理与远征回归。字体、缩放、焦点与鼠标命中需在实际客户端确认。建议同时启用星火远征与烽火驿站，检查两枚入口能否独立打开、对话刷新会否反复弹窗、返回上一页后是否仍能选择。
