-- 在框架根目录运行。只接受目录中的模块名，不从参数加载 Lua 文件。
package.path = "./scripts/?.lua"
local names, modules = dofile("tools/catalog.lua").read()
local name = arg[1]
local function usage()
    io.stderr:write("用法  lua5.1 tools/api.lua [模块名 | --find 关键词]，省略模块名列出全部模块\n")
    os.exit(1)
end

if name == "--find" then
    if not arg[2] or not arg[2]:find("%S") or arg[3] then usage() end
    local query, count = arg[2]:lower(), 0
    for _, key in ipairs(names) do
        local item, hits = modules[key], {}
        for _, values in ipairs({ { key }, item.fields, item.methods }) do
            for _, value in ipairs(values) do
                if value:lower():find(query, 1, true) then hits[#hits + 1] = value end
            end
        end
        if #hits > 0 then
            print(key, table.concat(hits, " "), item.guide, "tests/" .. item.suite .. ".lua")
            count = count + 1
        end
    end
    if count == 0 then
        io.stderr:write("未匹配到模块名、配置字段或构建器方法\n")
        os.exit(1)
    end
    return
end
if arg[2] or (name and not modules[name]) then usage() end

if not name then
    print("模块\t安装方式\t文档")
    for _, key in ipairs(names) do
        print(key, modules[key].group, modules[key].guide)
    end
    return
end

local entry = modules[name]
print("模块", name, "优先级", entry.priority)
print("入口", name == "worldgen" and "modworldgenmain.lua" or "modmain.lua")
print("安装", entry.install or "内置，可直接声明")
print("配置字段", table.concat(entry.fields, " "))
print("链式方法", table.concat(entry.methods, " "))
print("文档", entry.guide)
print("源码", entry.source)
print("回归测试", "lua5.1 tests/run.lua " .. entry.suite)
