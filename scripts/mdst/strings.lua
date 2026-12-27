local check = require("mdst.check")
local methods = require("mdst.methods")(
    "path text translations",
    nil,
    { translation = "translations" }
)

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
    return ctx:text(path, text)
end

return { methods = methods, prepare = prepare }
