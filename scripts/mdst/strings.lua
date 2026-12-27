local check = require("mdst.check")

-- Paths are arrays because some game keys contain punctuation.
local function prepare(ctx, c)
    local path = {}
    for i, key in ipairs(check.list(c.path, "path")) do
        path[i] = check.string(key, "path segment")
    end
    assert(#path > 0, "empty STRINGS path")
    local text = check.type(c.text, "string", "text")
    if c.translations ~= nil then
        for locale, translation in pairs(check.type(c.translations, "table", "translations")) do
            check.string(locale, "locale")
            check.type(translation, "string", "translation")
            if locale == ctx.args.locale then text = translation end
        end
    end
    local node = check.type(ctx:need("STRINGS"), "table", "STRINGS")
    for i, key in ipairs(path) do
        local id = table.concat(path, "\0", 1, i)
        local leaf = i == #path
        ctx.paths = ctx.paths or {}
        if ctx.paths[id] then
            assert(not leaf and ctx.paths[id] == "branch", "conflicting STRINGS path " .. key)
        end
        ctx.paths[id] = leaf and "leaf" or "branch"
        node = node and node[key]
        if node ~= nil then
            assert(leaf ~= (type(node) == "table"), "incompatible STRINGS path " .. key)
        end
    end
    return function() ctx:strings(path, text) end
end

return { prepare = prepare }
