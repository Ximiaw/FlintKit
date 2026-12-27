-- The engine loads scripts/prefabs/<file>.lua AFTER all modmain files.
-- Only finished bundles cross that boundary. The loader consumes each once.
local unpack_values = unpack or rawget(table, "unpack")
local pending = {}
local Bundle = {}

function Bundle.collect(ctx, file)
    assert(not pending[file], "pending prefab file " .. file)
    local prefabs = {}
    ctx.collect = function(...)
        for i = 1, select("#", ...) do
            prefabs[#prefabs + 1] = select(i, ...)
        end
    end
    return function()
        if #prefabs == 0 then return end
        assert(not pending[file], "pending prefab file " .. file)
        local files = rawget(ctx.env, "PrefabFiles") or {}
        files[#files + 1] = file
        ctx.env.PrefabFiles = files
        pending[file] = prefabs
    end
end

function Bundle.export(file)
    local prefabs = assert(pending[file], "no pending prefab file " .. file)
    pending[file] = nil
    return unpack_values(prefabs)
end

return Bundle
