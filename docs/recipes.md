# 配方和制作筛选器

在 `modmain.lua` 为两端声明相同的配方和筛选器。以下示例用游戏已有的材料与产物演示如何增加一种绳索制作方式，不需要额外资源。

```lua
local app = require("mdst").new(env)

app:recipes():new({
    name = "mdst_rope",
    ingredients = {
        { type = "cutgrass", amount = 2 },
        { type = "twigs", amount = 1 },
    },
    tech = "NONE",
    config = { product = "rope", numtogive = 1 },
    description = "用草和树枝搓一根绳。",
    filters = { "REFINE" },
}):finish()

app:finish()
```

`name` 是新配方 ID。`config.product` 指定已有产物，省略时游戏会生成与配方同名的预制件。框架不会自动创建产物。建议用模组前缀区分各自的配方。同一应用中的重名声明会在注册前失败；游戏已提供 `AllRecipes` 和 `CRAFTING_FILTERS` 时，框架也会检查与现有内容的冲突。

链式模式可用 `:add_filter("REFINE")` 向 `filters` 追加一项，或用 `:set_filters(list)` 一次替换整组。见[两种声明写法](api.md)。

## 配方字段

`app:recipes():new({...})` 接受下表字段。也可以在 `:new()` 后调用对应方法。所有 `set_*` 都会替换整个字段。

| 字段 | 方法 | 取值与行为 |
| --- | --- | --- |
| `name` | `set_name(id)` | 必填，小写标识符。 |
| `ingredients` | `set_ingredients(list)` | 必填，材料数组。允许显式传入空表。 |
| `kind` | `set_kind(kind)` | 默认 `"standard"` 调用 `AddRecipe2`。另见下方角色与拆解示例。 |
| `tech` | `set_tech(level)` | 默认 `"NONE"`。接受 `TECH` 的键名或科技表。 |
| `config` | `set_config(options)` | 原样传给游戏的配方参数，例如 `product`、`numtogive`、`nounlock`、`placer`、`atlas`、`image`、`canbuild`。产量须为正整数。 |
| `filters` | `set_filters(list)` | 附加筛选器 ID 数组，统一转大写。游戏决定默认分类。 |
| `description` | `set_description(text)` | 写入 `STRINGS.RECIPE_DESC[大写配方ID]` 并设置该配方的描述键，避免改动其他同产物配方的文案。若使用已有键，请仅传 `config.description`。 |

每份材料可使用原生 `Ingredient(...)` 对象，或以 `{ type = "log", amount = 2 }` 描述。还可用 `:add_ingredient(type, amount, atlas, deconstruct, image)` 逐份追加。后三项可省略，依次对应图集路径、是否继续拆解该材料、图标文件名。数量至少为 1。角色属性材料还须遵循游戏自身的数量规则。

### 角色限制

```lua
app:recipes():new()
    :set_name("mdst_artisan_boards")
    :set_kind("character")
    :add_ingredient("log", 3)
    :set_tech("SCIENCE_ONE")
    :set_filters({ "REFINE" })
    :set_config({ product = "boards", builder_tag = "mdst_artisan" })
    :finish()
```

`"character"` 使用 `AddCharacterRecipe`，须在 `config` 中指定 `builder_tag` 或 `builder_skill`。上例只供具有 `mdst_artisan` 标签的角色使用，角色需要另外定义。

### 拆解回收

```lua
app:recipes():new({
    kind = "deconstruct",
    name = "mdst_crate",
    ingredients = { { type = "boards", amount = 2 } },
}):finish()
```

`"deconstruct"` 使用 `AddDeconstructRecipe`。除 `kind` 外只填被拆解物的 ID 和返还材料。不接受科技、筛选器、制作描述或制作配置。拆解配方和普通配方共用 ID 空间。

## 自定义筛选器

```lua
app:filters():new()
    :set_name("MDST_WORKSHOP")
    :set_title("工坊")
    :set_icon("images/mdst_workshop.xml", "mdst_workshop.tex", 64)
    :finish()
```

在同一个应用完成注册前声明即可，框架先注册筛选器，再注册配方。在配方中设置 `filters = { "MDST_WORKSHOP" }`，引擎会将配方加入该分类。请自行提供和声明上例中的图集和图片资源。

| 字段 | 方法 | 取值与行为 |
| --- | --- | --- |
| `name` | `set_name(id)` | 必填，按大写 ID 注册。 |
| `title` | `set_title(text)` | 可选，写入 `STRINGS.UI.CRAFTING_FILTERS[大写ID]`。省略时需自行提供本地化文本。 |
| `atlas`、`image`、`image_size` | `set_icon(atlas, image, size)` | 前两项必填，可用字符串或引擎支持的函数。尺寸可选。 |
| `index` | `set_index(index)` | 可选，从 1 开始的插入位置。省略则追加。 |
| `custom_pos` | `set_custom_pos(enabled)` | 可选，为 `true` 时由模组自行安排入口，游戏不放入默认网格。 |

筛选器定义不接受 `recipes`。要给已注册的配方追加分类，可在 `app:finish()` 后调用 `env.AddRecipeToFilter("rope", "MDST_WORKSHOP")`。游戏可能忽略尚不存在的筛选器，请留意跨模组加载顺序与拼写。

## 引擎接口参考

可对照公开脚本镜像中的 [模组注册函数](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/modutil.lua#L621-L731)、[材料和配方定义](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/recipe.lua)、[内置筛选器](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/recipes_filter.lua) 和 [制作菜单文本读取逻辑](https://github.com/taichunmin/dont-starve-together-game-scripts/blob/master/widgets/redux/craftingmenu_details.lua#L287-L307)。具体行为以本机游戏版本为准。
