---@diagnostic disable: undefined-global
-- tests/buffers_spec.lua -- files that are open while references to them change.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

local REF = 'require("a.b")\n'
local NEW = 'require("a.c")\n'

describe("open buffers", function()
  after_each(F.done)

  it("keep their unsaved text, also when the name has special characters", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["[x].lua"] = REF })
    local buf = F.open(dir .. "/[x].lua")
    vim.bo[buf].filetype = "lua"
    vim.api.nvim_buf_set_lines(buf, 0, 0, false, { "-- unsaved" })
    F.rename("lua/a/b.lua", "lua/a/c.lua")
    assert.equals('-- unsaved\nrequire("a.c")', F.text(buf))
    assert.equals(REF, F.read(dir .. "/[x].lua"))
  end)

  it("of a similar name do not keep a file from being updated", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF, ["x.lua.bak"] = "" })
    F.open(dir .. "/x.lua.bak")
    F.rename("lua/a/b.lua", "lua/a/c.lua")
    assert.equals(NEW, F.read(dir .. "/x.lua"))
  end)

  it("without a filetype are updated, too", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local buf = F.open(dir .. "/x.lua")
    vim.bo[buf].filetype = ""
    F.rename("lua/a/b.lua", "lua/a/c.lua")
    assert.equals('require("a.c")', F.text(buf))
  end)

  it("that cannot be changed are updated on disk", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local buf = F.open(dir .. "/x.lua")
    vim.bo[buf].filetype = "lua"
    vim.bo[buf].modifiable = false
    F.rename("lua/a/b.lua", "lua/a/c.lua")
    assert.equals(NEW, F.read(dir .. "/x.lua"))
  end)

  it("that are no files are left alone", function()
    F.project({ ["lua/a/b.lua"] = "" })
    local scratch = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(scratch, "preview.lua")
    local index = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(index, "gitsigns:///p/.git/:0:x.lua")
    for _, buf in ipairs({ scratch, index }) do
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'require("a.b")' })
      vim.bo[buf].filetype = "lua"
    end
    F.rename("lua/a/b.lua", "lua/a/c.lua")
    assert.equals('require("a.b")', F.text(scratch))
    assert.equals('require("a.b")', F.text(index))
  end)
end)
