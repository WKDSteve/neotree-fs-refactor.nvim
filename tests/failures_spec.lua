---@diagnostic disable: undefined-global
-- tests/failures_spec.lua -- a reference that could not be updated is named, not swallowed.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")
local uv = vim.uv or vim.loop

local REF = 'require("a.b")\n'

describe("failures", function()
  after_each(F.done)

  it("names a file that cannot be written, and updates the others", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["locked.lua"] = REF, ["x.lua"] = REF })
    assert(uv.fs_chmod(dir .. "/locked.lua", 292)) -- 0444
    if uv.fs_access(dir .. "/locked.lua", "W") then
      print("n/a  this user may write read-only files")
      return
    end
    local result = F.rename("lua/a/b.lua", "lua/a/c.lua")
    assert(uv.fs_chmod(dir .. "/locked.lua", 420))
    assert.equals(REF, F.read(dir .. "/locked.lua"))
    assert.equals('require("a.c")\n', F.read(dir .. "/x.lua"))
    assert.equals(1, result.files_changed)
    assert.is_true(F.said():find("Not updated: locked.lua", 1, true) ~= nil, F.said())
  end)

  it("names a buffer that auto_save could not write", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local buf = F.open(dir .. "/x.lua")
    vim.bo[buf].filetype = "lua"
    vim.bo[buf].readonly = true
    F.rename("lua/a/b.lua", "lua/a/c.lua", { auto_save = true })
    assert.equals('require("a.c")', F.text(buf))
    assert.equals(REF, F.read(dir .. "/x.lua"))
    assert.is_true(F.said():find("Not saved: x.lua", 1, true) ~= nil, F.said())
  end)
end)
