-- Validators return their input, so validated values can be captured by callbacks.
local check = {}

function check.type(v, expected, label)
    assert(type(v) == expected, label .. " must be a " .. expected .. ", got " .. type(v))
    return v
end

function check.string(v, label)
    assert(type(v) == "string" and v:find("%S"), label .. " must be a non-empty string")
    return v
end

function check.id(v, label)
    assert(type(v) == "string" and v:match("^[a-z_][a-z0-9_]*$"),
        label .. " must match [a-z_][a-z0-9_]*")
    return v
end

function check.number(v, label, min, max)
    assert(type(v) == "number" and v > -math.huge and v < math.huge,
        label .. " must be a finite number")
    if min then assert(v >= min, label .. " must be >= " .. min) end
    if max then assert(v <= max, label .. " must be <= " .. max) end
    return v
end

function check.list(v, label)
    check.type(v, "table", label)
    local n = 0
    for key in pairs(v) do
        assert(type(key) == "number" and key >= 1 and key % 1 == 0, label .. " must be an array")
        n = n + 1
    end
    for i = 1, n do
        assert(v[i] ~= nil, label .. " must be a dense array")
    end
    return v
end

return check
