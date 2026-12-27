---@diagnostic disable: undefined-global
-- TESTS/ts_stat_spec.lua -- only a line that can hold an import asks the file system.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

describe("the file system while a script is read", function()
  after_each(F.done)

  it("is not asked for every line", function()
    local body = ("const a = 1\n"):rep(500)
    local dir = F.project({ ["x.ts"] = 'import a from "./u"\n' .. body, ["u.ts"] = "" })
    local uv = vim.uv
    local stat, calls = uv.fs_stat, 0
    uv.fs_stat = function(...)
      calls = calls + 1
      return stat(...)
    end
    F.rename("u.ts", "v.ts")
    uv.fs_stat = stat
    assert.equals('import a from "./v"\n' .. body, F.read(dir .. "/x.ts"))
    assert.is_true(calls < 200, "fs_stat calls: " .. calls)
  end)
end)
