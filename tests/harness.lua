-- 依存なしのちっちゃいテストハーネス
local M = {}

local tests = {}
local failures = 0
local assertions = 0

function M.test(name, fn)
    tests[#tests + 1] = { name = name, fn = fn }
end

function M.eq(actual, expected, label)
    assertions = assertions + 1
    if actual ~= expected then
        failures = failures + 1
        error(string.format("%s: expected %s, got %s", label or "eq", vim.inspect(expected), vim.inspect(actual)), 2)
    end
end

function M.ok(value, label)
    assertions = assertions + 1
    if not value then
        failures = failures + 1
        error(string.format("%s: expected truthy", label or "ok"), 2)
    end
end

function M.run()
    for _, t in ipairs(tests) do
        local ok, err = pcall(t.fn)
        if ok then
            io.write(string.format("  ok   %s\n", t.name))
        else
            io.write(string.format("  FAIL %s\n       %s\n", t.name, err))
        end
    end
    io.write(string.format("\n%d assertions, %d failure(s)\n", assertions, failures))
    return failures == 0
end

return M
