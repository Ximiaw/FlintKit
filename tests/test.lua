local test = { count = 0, failures = 0 }

function test.raises(fragment, fn)
    local ok, message = pcall(fn)
    assert(not ok, "expected error containing " .. fragment)
    assert(tostring(message):find(fragment, 1, true),
        "expected error containing " .. fragment .. ", got " .. tostring(message))
end

return setmetatable(test, {
    __call = function(self, name, fn)
        self.count = self.count + 1
        local ok, message = xpcall(fn, debug.traceback)
        if not ok then
            self.failures = self.failures + 1
            io.stderr:write("FAIL ", name, "\n", message, "\n")
        end
    end,
})
