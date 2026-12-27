local test = require("tests.test")
local mdst = require("mdst")
local methods = require("mdst.methods")

test("optional module shortcuts are local and never replace application methods or state", function()
    local app, other = mdst.new({}), mdst.new({})
    local adapter = {
        methods = methods("id enabled"),
        prepare = function(_, c)
            assert(c.enabled == false)
            return function() end
        end,
    }
    local finish = app.finish
    for _, name in ipairs({ "record", "finish", "file", "publish", "current", "context" }) do
        app:use(name, adapter)
    end
    assert(not other.record and app.finish == finish and not app.file and not app.publish and not app.current)
    local declaration = app:record():new():set_id("entry"):set_enabled(false)
    app:module("finish"):new():set_enabled(false)
    app:module("file"):new():set_enabled(false)
    test.raises("call :new()", function() app:record():set_id("bad") end)
    app:prepare()
    test.raises("ready", function() declaration:set_enabled(true) end)
    app:finish()
    test.raises("finished", function() app:record() end)
end)

test("batch validates all entries before queuing and preserves the original order and index", function()
    local log = {}
    local app = mdst.new({}):use("record", {
        prepare = function(ctx, c)
            ctx:claim("record", c.id)
            return function() log[#log + 1] = c.id end
        end,
    })
    local batch = { { id = "one" }, { id = "two" } }
    test.raises("dense array", function() app:add_many("record", { [2] = {} }) end)
    test.raises("record config[2]", function() app:add_many("record", { batch[1], false }) end)
    assert(#app.queue == 0)
    assert(app:add_many("record", {}) == app and app:add_many("record", batch) == app)
    batch[1].id = "edited"
    app:add("record", { id = "three" }):finish()
    assert(table.concat(log, ",") == "one,two,three")
    test.raises("finished", function() app:add_many("record", {}) end)
    local env = { STRINGS = {} }
    local broken = mdst.new(env)
    broken:strings():new():set_path({ "ALPHA" }):set_text("1")
    broken:add_many("strings", { { path = { "BETA" }, text = "2" }, { path = {}, text = "3" } })
    test.raises("prepare strings[3]", function() broken:finish() end)
    assert(not next(env.STRINGS))
end)

test("list and keyed additions copy templates, reject collisions and preserve false", function()
    local app = mdst.new({})
    require("mdst.foundations")(app)
    local base = { fields = { { name = "first", type = "byte" } } }
    local a = app:network():new(base):add_field({ name = "second", type = "bool", default = false })
    local b = app:network():new(base)
    assert(#base.fields == 1 and #b.config.fields == 1 and a.config.fields[2].default == false)
    local cost = { hunger = 2 }
    local s = app:skill():new({ cost = cost }):add_cost("health", 1):set_enabled(false)
    assert(not cost.health and s.config.cost.health == 1 and s.config.enabled == false)
    test.raises("duplicate cost", function() s:add_cost("hunger", 7) end)
    test.raises("requires a key", function() s:add_cost("hunger") end)
    test.raises("entry is missing", function() a:add_field(nil) end)
    test.raises("dense array", function() b:set_fields({ [2] = {} }):add_field({}) end)
    assert(a.set_fileds == nil)
    test.raises("duplicate builder", function() methods("id id") end)
    test.raises("undeclared field", function() methods("id", { part = "parts" }) end)
end)

test("resources, text, ingredients and native prefabs support fluent registration", function()
    local env = { STRINGS = {} }
    function env.AddMinimapAtlas(path) env.map = path end
    function env.RegisterInventoryItemAtlas(_, image) env.icon = image end
    function env.AddIngredientValues(names, tags, cooked, dried)
        assert(names[1] == "seed" and tags.veggie == .5 and cooked == false and dried == false)
        env.food = true
    end
    function env.Prefab(name, fn) return { name = name, fn = fn } end
    local app = mdst.new(env, { locale = "zh" }):prefab_file("test_seed")
    local asset, factory = {}, function() return 42 end
    app:resources():new():add_asset(asset):add_map("map.xml"):add_icon({ atlas = "bag.xml", image = "seed.tex" })
    app:strings():new():set_path({ "SEED" }):set_text("Seed"):add_translation("zh", "种子")
    app:cooking():new():add_name("seed"):add_tag("veggie", .5):set_cancook(false):set_candry(false)
    app:prefabs():new():set_prefab_name("seed"):set_factory(factory)
    app:finish()
    assert(env.Assets[1] == asset and env.map == "map.xml" and env.icon == "seed.tex")
    assert(env.food and env.STRINGS.SEED == "种子" and mdst.export("test_seed").fn == factory)
end)

test("prefab and recipe collection helpers leave shared templates intact", function()
    local app = mdst.new({})
    local icon = {}
    local source = { tags = { "first" }, assets = { icon }, prefabs = { "flint" } }
    local item = app:prefabs():new(source):add_asset({}):add_tag("second"):add_prefab("twig")
    assert(#source.tags == 1 and #source.assets == 1 and #source.prefabs == 1)
    assert(item.config.assets[1] == icon and #item.config.assets == 2)
    assert(item.config.tags[2] == "second" and item.config.prefabs[2] == "twig")
    local filters = { "TOOLS" }
    local recipe = app:recipes():new({ filters = filters }):add_filter("REFINE")
    assert(#filters == 1 and recipe.config.filters[2] == "REFINE")
end)

test("optional field audit collects typos before prepare, without registering or rejecting old metadata", function()
    local audit = require("mdst.audit")
    local env = { STRINGS = {} }
    local app = mdst.new(env)
    app:add("strings", { path = { "GREET" }, text = "hi", traslations = {}, extra = false })
    app:add("prefabs", { prefab_name = "p", bank = "b", bnak = "typo", animation = "idle", inventory_item = true })
    app:add("filters", { name = "x", atlas = "a", image_size = 3, image = "y" })
    app:character():new():set_info("alpha"):set_status(1, 2, 3):set_skin_normal("build"):set_combat_bonus(2)
    app:use("custom", { prepare = error, config_fields = "id field" })
    app:use("free", { prepare = error, methods = { set_flag = error }, config_fields = false })
    app:add("custom", { id = "a", field = true, typo = 1 }):add("free", { any = true })
    local issues = audit.scan(app)
    assert(#issues == 4 and issues[1]:find("extra") and issues[2]:find("traslations"))
    assert(issues[3] == "prefabs[2]: unknown field bnak (did you mean bank?)" and issues[4]:find("typo"))
    test.raises("strings[1]", function() audit.check(app) end)
    assert(app.state == "open" and not next(env.STRINGS))
    local ok = mdst.new(env):add("strings", { path = { "GREET" }, text = "hi", extra = false })
    ok:finish()
    assert(env.STRINGS.GREET == "hi")
    test.raises("before prepare", function() audit.scan(ok) end)
end)
