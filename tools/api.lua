-- 在框架根目录运行。只接受目录中的模块名，不从参数加载 Lua 文件。
package.path = "./scripts/?.lua"
local names, modules = dofile("tools/catalog.lua").read()
local name = arg[1]
if arg[2] or (name and not modules[name]) then
    io.stderr:write("用法  lua5.1 tools/api.lua [模块名]，省略模块名列出全部模块\n")
    os.exit(1)
end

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
