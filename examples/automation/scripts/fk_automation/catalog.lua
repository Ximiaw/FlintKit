-- 工序的秒数为偶数。每个档位完成时才从同一个锅炉结算，零档统一停机。
local function job(label, seconds, cost, product, inputs)
    return { label = label, seconds = seconds, cost = cost, product = product, inputs = inputs }
end

local function fuel(label, item, units)
    return { label = label, fuel = item, units = units }
end

return {
    {
        key = "boiler", name = "大肚蒸汽炉", tech = "SCIENCE_ONE",
        recipe = { { "cutstone", 2 }, { "boards", 2 }, { "goldnugget", 2 } },
        desc = "左键开仓，右键选燃料。供能半径12。",
        modes = {
            fuel("木炭 +12", "charcoal", 12), fuel("松果 +3", "pinecone", 3),
            fuel("树枝 +1", "twigs", 1), fuel("木头 +5", "log", 5), { label = "仅风力" },
        },
    },
    {
        key = "reaper", name = "螳螂收割机", tech = "SCIENCE_ONE",
        recipe = { { "twigs", 6 }, { "flint", 4 }, { "rope", 2 } },
        desc = "每6秒采摘半径8内的一株成熟植物。",
        modes = {
            job("混采", 6, 1), job("割草", 6, 1, "cutgrass"),
            job("剪枝", 6, 1, "twigs"), job("摘浆果", 6, 1, "berries"),
        },
    },
    {
        key = "mill", name = "咬木压料机", tech = "SCIENCE_ONE",
        recipe = { { "boards", 2 }, { "rope", 2 }, { "flint", 3 } },
        desc = "压板、搓绳、切石或造纸。",
        modes = {
            job("3草→绳", 8, 1, "rope", { cutgrass = 3 }),
            job("3木→木板", 12, 2, "boards", { log = 3 }),
            job("3石→石砖", 12, 2, "cutstone", { rocks = 3 }),
            job("3芦苇→纸", 16, 3, "papyrus", { cutreeds = 3 }),
        },
    },
    {
        key = "drill", name = "啄岩钻井架", tech = "SCIENCE_TWO",
        recipe = { { "cutstone", 3 }, { "goldnugget", 4 }, { "gears", 1 } },
        desc = "深掘矿物，不破坏地表矿石。",
        modes = {
            job("石头", 16, 3, "rocks"), job("燧石", 20, 4, "flint"),
            job("硝石", 32, 6, "nitre"), job("金块", 60, 12, "goldnugget"),
        },
    },
    {
        key = "kiln", name = "烟囱炭窑", tech = "SCIENCE_ONE",
        recipe = { { "cutstone", 3 }, { "charcoal", 4 }, { "twigs", 4 } },
        desc = "焖炭、烧灰或烘烤浆果。",
        modes = {
            job("1木→木炭", 16, 2, "charcoal", { log = 1 }),
            job("1枝→灰烬", 6, 1, "ash", { twigs = 1 }),
            job("1浆果→烤浆果", 6, 1, "berries_cooked", { berries = 1 }),
        },
    },
    {
        key = "lathe", name = "独眼装配台", tech = "SCIENCE_TWO",
        recipe = { { "transistor", 2 }, { "boards", 3 }, { "gears", 1 } },
        desc = "装配齿轮、电器元件与修船套装。",
        modes = {
            job("3金2砖→齿轮", 48, 12, "gears", { goldnugget = 3, cutstone = 2 }),
            job("2金1砖→电器元件", 20, 4, "transistor", { goldnugget = 2, cutstone = 1 }),
            job("2板2绳→船补丁", 18, 4, "boatpatch", { boards = 2, rope = 2 }),
        },
    },
    {
        key = "wind", name = "破帆风轮", tech = "SCIENCE_TWO",
        recipe = { { "boards", 3 }, { "silk", 6 }, { "transistor", 2 } },
        desc = "每20秒充1压，雨雪翻倍。洞穴无风。",
        modes = { job("集风", 20, 0) },
    },
}
