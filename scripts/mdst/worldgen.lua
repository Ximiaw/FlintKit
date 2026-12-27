-- 一个声明描述一个群落。预检后按地皮 → 房间 → 区域 → 挂接顺序提交。
local check = require("mdst.check")
local methods = require("mdst.methods")(
    "id tiles rooms tasks patches",
    { tile = "tiles", room = "rooms", task = "tasks", patch = "patches" }
)
local WorldGen = {}
local ranges = { LAND = true, OCEAN = true, NOISE = true, IMPASSABLE = true }

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    assert(not seen[value], "cyclic worldgen data")
    local result = {}
    seen[value] = true
    for k, v in pairs(value) do result[k] = copy(v, seen) end
    seen[value] = nil
    return result
end

local function list(value, key)
    if value == nil then return {} end
    return check.list(value, key)
end

local function count(n, label)
    if type(n) == "function" then return end
    check.number(n, label, 1)
    assert(n % 1 == 0, label .. " must be an integer")
end

local function surface(spec, label)
    check.type(spec, "table", label)
    check.string(spec.name, label .. ".name")
    check.string(spec.noise_texture, label .. ".noise_texture")
end

local function tiles(ctx, c, existing)
    local ids = {}
    local add = #c.tiles > 0 and ctx:api("AddTile")
    for _, t in ipairs(c.tiles) do
        local id = check.id(t.id, "tile.id"):upper()
        ctx:claim("worldgen.tile", id)
        assert(not existing[id], "existing tile " .. id)
        ids[id] = true
        surface(t.ground, "ground")
        surface(t.minimap, "minimap")
        if t.turf ~= nil then check.string(t.turf.name, "turf.name") end
        if t.data ~= nil then
            check.type(t.data, "table", "tile.data")
            assert(t.data.old_static_id == nil, "tile.data.old_static_id is reserved")
        end
        if t.range ~= nil then
            t.range = check.string(t.range, "tile.range"):upper()
            assert(ranges[t.range], "invalid tile range")
        end
    end
    return function()
        for _, t in ipairs(c.tiles) do
            add(t.id:upper(), t.range or "LAND", t.data or {}, t.ground, t.minimap, t.turf)
        end
    end, function(name)
        local key = check.string(name, "tile"):upper()
        assert(ids[key] or existing[key] ~= nil, "unknown tile " .. key)
        return key
    end
end

local function rooms(ctx, c, tile)
    local ids = {}
    local add = #c.rooms > 0 and ctx:api("AddRoom")
    local inject
    for _, r in ipairs(c.rooms) do
        ctx:claim("worldgen.room", check.id(r.id, "room.id"))
        ids[r.id] = true
        r.tile = tile(r.tile)
        local data = check.type(r.data, "table", "room.data")
        local items = check.type(data.contents, "table", "room.contents")
        if items.distributepercent ~= nil then check.number(items.distributepercent, "density", 0, 1) end
        if items.countprefabs ~= nil then
            for name, n in pairs(check.type(items.countprefabs, "table", "countprefabs")) do
                count(n, check.string(name, "prefab"))
            end
        end
        if r.insert_into ~= nil then
            inject = ctx:api("AddTaskPreInit")
            for name, n in pairs(check.type(r.insert_into, "table", "insert_into")) do
                count(n, check.string(name, "target task"))
            end
        end
    end
    return ids, function(ground)
        for _, room in ipairs(c.rooms) do
            room.data.value = assert(ground[room.tile], room.tile)
            add(room.id, room.data)
            for task, n in pairs(room.insert_into or {}) do
                local id, amount = room.id, n
                inject(task, function(def)
                    if def.room_choices[id] == nil then def.room_choices[id] = amount end
                end)
            end
        end
    end
end

local function tasks(ctx, c, tile, ids)
    local add = #c.tasks > 0 and ctx:api("AddTask")
    local inject
    for _, t in ipairs(c.tasks) do
        ctx:claim("worldgen.task", check.id(t.id, "task.id"))
        t.tile = tile(t.tile)
        check.type(t.data, "table", "task.data")
        check.string(t.data.background_room, "background_room")
        assert(next(check.type(t.rooms, "table", "task.rooms")), "task.rooms cannot be empty")
        for id, n in pairs(t.rooms) do
            assert(ids[id], "unknown room " .. tostring(id))
            count(n, "room count")
        end
        if t.data.room_choices ~= nil then check.type(t.data.room_choices, "table", "room_choices") end
        for id, n in pairs(t.data.room_choices or {}) do
            assert(not t.rooms[id], "duplicate room " .. id)
            count(n, check.string(id, "room"))
        end
        t.tasksets = list(t.tasksets, "tasksets")
        for _, name in ipairs(t.tasksets) do
            check.string(name, "taskset")
            inject = ctx:api("AddTaskSetPreInit")
        end
    end
    return function(ground)
        for _, t in ipairs(c.tasks) do
            local data, id = t.data, t.id
            data.room_bg = assert(ground[t.tile], t.tile)
            data.room_choices = data.room_choices or {}
            for room, n in pairs(t.rooms) do data.room_choices[room] = n end
            add(id, data)
            for _, set in ipairs(t.tasksets) do
                inject(set, function(def)
                    for _, name in ipairs(def.tasks) do if name == id then return end end
                    def.tasks[#def.tasks + 1] = id
                end)
            end
        end
    end
end

local hooks = {
    room = "AddRoomPreInit", task = "AddTaskPreInit", taskset = "AddTaskSetPreInit", level = "AddLevelPreInit",
}

function WorldGen.adapter()
    local function prepare(ctx, config)
        local c = copy(config)
        ctx:claim("worldgen", check.id(c.id, "worldgen.id"))
        for _, key in ipairs({ "tiles", "rooms", "tasks", "patches" }) do c[key] = list(c[key], key) end
        assert(#c.tiles + #c.rooms + #c.tasks + #c.patches > 0, "empty worldgen declaration")
        local ground = ctx:need("WORLD_TILES")
        local register, tile = tiles(ctx, c, ground)
        local ids, add_rooms = rooms(ctx, c, tile)
        local add_tasks = tasks(ctx, c, tile, ids)
        for _, p in ipairs(c.patches) do
            p.add = ctx:api(assert(hooks[p.kind], "unknown worldgen hook"))
            check.string(p.target, "target")
            check.type(p.fn, "function", "patch.fn")
        end
        return function()
            register()
            add_rooms(ground)
            add_tasks(ground)
            for _, p in ipairs(c.patches) do p.add(p.target, p.fn) end
        end
    end
    return { methods = methods, prepare = prepare }
end

return WorldGen
