local test = require("tests.test")
local mock = require("tests.entity")
local root = os.getenv("MDST_EXAMPLE") or "examples/expedition"

local function run(path, env)
    local file = root .. "/" .. path .. ".lua"
    if setfenv then return setfenv(assert(loadfile(file)), env)() end
    return assert(loadfile(file, "t", env))()
end

local function yes() return true end
local function fixture(master)
    local ui = require("tests.widgets")()
    local state = { now = 0, ui = ui }
    local world = {
        ismastersim = master, HasTag = yes,
        Map = { IsAboveGroundAtPoint = yes, IsPassableAtPoint = yes, GetPlatformAtPoint = mock.noop,
            GetTileAtPoint = function() return 275 end },
        topology = { ids = { "woods:0:fk_star_hollow" }, nodes = { { x = 48, y = -12 } } },
    }
    state.world = world
    local G = {
        STRINGS = {}, BODYTEXTFONT = "font", TheWorld = world, WORLD_TILES = { FK_STARDUST = 275 },
        CreateEntity = mock.new, GetTime = function() return state.now end,
        net_byte = mock.netvar(0), net_uint = mock.netvar(1), net_bool = mock.netvar(false),
        net_string = mock.netvar(""),
        TheSim = { FindEntities = function() return {} end },
    }
    local env = {
        GetModConfigData = require("tests.style"),
        GLOBAL = G, modname = "fk_expedition", require = ui.require,
        Prefab = function(id, fn) return { name = id, fn = fn } end,
        AddPlayerPostInit = function(fn) state.attach = fn end,
        AddClassPostConstruct = function(path, fn)
            assert(path == "widgets/controls")
            state.build = fn
        end,
        AddModRPCHandler = function(ns, name, fn)
            assert(ns == "fk_expedition" and name == "act")
            state.rpc = fn
        end,
        GetModRPC = function(ns, name) return ns .. "." .. name end,
        SendModRPCToServer = function(id, action, ...)
            assert(id == "fk_expedition.act")
            if action == "buy" or action == "sell" then
                assert(select("#", ...) == 1 and (...) == 1)
            else
                assert(select("#", ...) == 0)
            end
            state.sent = action
        end,
    }
    env.env = env
    local info = {}
    run("modinfo", info)
    assert(info.dst_compatible and info.all_clients_require_mod)
    run("modmain", env)
    assert(env.PrefabFiles[1] == "fk_expedition" and #ui.widgets == 0)
    local prefab = run("scripts/prefabs/fk_expedition", { require = require })
    G.SpawnPrefab = function(id)
        assert(prefab.name == id)
        state.guard = prefab.fn()
        return state.guard
    end
    state.spawn = G.SpawnPrefab
    function state.player()
        local p = mock.new()
        p:AddTag("player")
        if master then p:AddComponent("health") end
        state.attach(p)
        return p
    end
    function state.act(p, action)
        state.now = state.now + 1
        if action == "buy" or action == "sell" then
            return state.rpc(p, action, p.fk_explorer:get("request"))
        end
        return state.rpc(p, action)
    end
    return state
end

test("expedition: full journey across a player save, resume, payout and return trip", function()
    local s = fixture(true)
    local p = s.player()
    local trained = 0
    p:ListenForEvent("fk_trained", function() trained = trained + 1 end)
    for action in ("accept buy buy equip upgrade socket train train promote travel enter strike"):gmatch("%S+") do
        assert(s.act(p, action), action)
    end
    assert(trained == 2 and p.fk_power == 15 and p.fk_explorer:get("power") == 15)
    assert(p.fk_shop:balance() == 50 and p.fk_shop:count("stardust") == 0)
    assert(p.fk_ruins.data.hp == 33 and not s.act(p, "travel"))
    local record = {}
    p:OnSave(record)
    p:Remove()
    assert(s.guard.removed)
    local q = s.player()
    q.Physics:Teleport(48, 0, -12)
    q:OnLoad(record)
    assert(q.fk_ruins.state == "paused" and q.fk_quest:state() == "active")
    assert(s.act(q, "enter") and q.fk_ruins.data.hp == 33 and q.fk_ruins:remaining() == 43)
    assert(s.act(q, "strike") and q.fk_ruins.index == 2)
    for _ = 1, 3 do assert(s.act(q, "strike")) end
    assert(s.guard.removed and q.fk_quest:state() == "ready" and q.fk_ruins.wins == 1)
    assert(s.act(q, "claim") and not s.act(q, "claim"))
    assert(q.fk_shop:balance() == 70 and q.fk_power == 18 and q.fk_career:progress().level == 3)
    assert(s.act(q, "travel") and not q.fk_origin and q.Transform:GetWorldPosition() == 0)
end)

test("expedition: reject spoofed actions, duplicate requests, ghosts and unavailable destinations", function()
    local s = fixture(true)
    local p, other = s.player(), s.player()
    assert(not s.rpc(nil, "buy") and not s.rpc(p, "buy", 3) and not s.rpc(p, "credit"))
    assert(not s.rpc(p, {}) and not s.rpc(p, "buy", nil))
    assert(not s.rpc(p, "buy", 1, 2) and not s.rpc(p, "buy") and not s.rpc(p, "enter", 1))
    assert(s.rpc(p, "buy", 1) and not s.rpc(p, "buy", 2) and p.fk_shop:balance() == 55)
    s.now = s.now + 2
    assert(not s.rpc(p, "buy", 1) and p.fk_shop:balance() == 55)
    assert(s.act(p, "sell") and p.fk_shop:balance() == 57 and other.fk_shop:balance() == 60)
    p.tags.playerghost = true
    assert(not s.act(p, "train"))
    p.tags.playerghost = nil
    s.world.topology.ids = {}
    assert(not s.act(p, "travel") and not p.fk_origin)
    assert(s.act(p, "enter") and s.act(p, "leave") and s.guard.removed)
end)

test("expedition: nested save damage locks actions and preserves the original record", function()
    local s = fixture(true)
    local p = s.player()
    local record = p.fk_record:save()
    record.data.town.shop.coins = 3
    record.data.growth.career.level = -1
    assert(not p.fk_record:load(record) and p.fk_record:save() == record)
    assert(p.fk_shop:balance() == 60)
    assert(not s.act(p, "buy") and p.fk_explorer:get("hint"):find("保留"))
end)

test("expedition: invalid final room leaves town, growth, origin and HUD unchanged until recovery", function()
    local s = fixture(true)
    local p, q = s.player(), s.player()
    for action in ("accept buy equip train travel enter"):gmatch("%S+") do assert(s.act(p, action)) end
    local bad, good = p.fk_record:save(), p.fk_record:save()
    local town, growth = q.fk_explorer:get("town"), q.fk_explorer:get("growth")
    bad.data.ruins.index = 13
    assert(not q.fk_record:load(bad) and q.fk_record:save() == bad)
    assert(q.fk_shop:balance() == 60 and q.fk_quest:state() == "open" and not q.fk_origin)
    assert(q.fk_power == 0 and not q.fk_gear:equipped("weapon") and q.fk_career:progress().xp == 0)
    assert(q.fk_explorer:get("town") == town and q.fk_explorer:get("growth") == growth)
    assert(q.fk_ruins.state == "idle" and q.fk_record:load(good) and not q.fk_record.blocked)
    assert(q.fk_shop:balance() == 55 and q.fk_quest:state() == "active" and q.fk_origin)
    assert(q.fk_power == 6 and q.fk_career:progress().xp == 5 and q.fk_ruins.state == "paused")
end)

test("expedition: remote client renders 13 commands without acquiring server controllers", function()
    local s = fixture(false)
    local p = s.player()
    assert(not p.fk_shop and not p.fk_ruins and not p.fk_record and not p.fk_gear)
    assert(not p.fk_explorer:set("power", 10) and not s.spawn("fk_ruin_guard").components.health)
    s.build(s.ui.controls(p))
    local buttons = s.ui.labels
    local book = buttons["星火远征"]
    local draw = book.parent.draw
    assert(book.parent.x + book.x - book.image.width / 2 >= 170)
    buttons["买星砂 · 5 币"].click()
    assert(not s.sent)
    local function receive(key, value)
        p.fk_explorer.vars[key]:set(value)
        draw()
    end
    local function click(label, expected)
        s.sent = nil
        assert(buttons[label], label).click()
        assert(s.sent == expected, label)
    end
    receive("quest", "open")
    local function visible_line(text)
        for _, w in ipairs(s.ui.widgets) do
            if w.text == text and not w.parent.hidden then return true end
        end
    end
    receive("hint", "进度加载失败，已保留原始存档")
    book.click()
    assert(visible_line("进度加载失败，已保留原始存档"))
    receive("hint", "")
    click("接取委托", "accept")
    click("领取奖励", nil)
    receive("quest", "ready")
    click("领取奖励", "claim")
    click("买星砂 · 5 币", "buy")
    click("卖星砂 · 2 币", "sell")
    receive("hint", "已经出售")
    assert(visible_line("已经出售"))
    click("整备", nil)
    assert(not visible_line("已经出售"))
    click("接取委托", nil)
    click("穿戴", "equip")
    click("强化", nil)
    receive("equipped", true)
    click("卸下", "equip")
    click("强化", "upgrade")
    click("镶嵌", "socket")
    click("修炼", "train")
    click("转职", "promote")
    click("遗迹", nil)
    click("前往星林", "travel")
    receive("away", true)
    click("返回原地", "travel")
    click("进入遗迹", "enter")
    receive("run", "paused")
    click("继续挑战", "enter")
    click("攻击守卫", nil)
    receive("run", "active")
    click("返回原地", nil)
    click("攻击守卫", "strike")
    click("放弃挑战", "leave")
    p.tags.playerghost = true
    draw()
    local ghost_hint
    for _, widget in ipairs(s.ui.widgets) do
        if widget.text == "复活后可继续远征" then ghost_hint = widget end
    end
    assert(ghost_hint and buttons["攻击守卫"].disabled)
    click("攻击守卫", nil)
    p.tags.playerghost = nil
    draw()
    assert(ghost_hint.text ~= "复活后可继续远征")
    click("攻击守卫", "strike")
end)
