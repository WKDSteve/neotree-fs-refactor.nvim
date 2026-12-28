---@diagnostic disable: undefined-global
-- TESTS/ts_stat_spec.lua -- only a line that can hold an import asks the file system.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---Rename u.ts to v.ts.
---@return integer calls How often the file system was asked for a path
local function rename_counting()
  local uv = vim.uv
  local stat, calls = uv.fs_stat, 0
  uv.fs_stat = function(...)
    calls = calls + 1
    return stat(...)
  end
  F.rename("u.ts", "v.ts")
  uv.fs_stat = stat
  return calls
end

describe("the file system while a script is read", function()
  after_each(F.done)

  it("is not asked for every line", function()
    local body = ("const a = 1\n"):rep(500)
    local dir = F.project({ ["x.ts"] = 'import a from "./u"\n' .. body, ["u.ts"] = "" })
    local calls = rename_counting()
    assert.equals('import a from "./v"\n' .. body, F.read(dir .. "/x.ts"))
    assert.is_true(calls < 200, "fs_stat calls: " .. calls)
  end)

  it("is asked once for a file, not for each of its imports", function()
    local body = ('import a from "./other"\n'):rep(300)
    F.project({ ["x.ts"] = 'import a from "./u"\n' .. body, ["u.ts"] = "", ["other.ts"] = "" })
    local calls = rename_counting()
    assert.is_true(calls < 200, "fs_stat calls: " .. calls)
  end)
end)
