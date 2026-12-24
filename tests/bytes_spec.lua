---@diagnostic disable: undefined-global
-- tests/bytes_spec.lua -- a file on disk changes in the rewritten names and nowhere else.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")
local uv = vim.uv or vim.loop

local LUA = { ["lua/a/b.lua"] = "return {}\n" }

---@param before string
---@return string after
local function after(before)
  local dir = F.project(vim.tbl_extend("force", LUA, { ["x.lua"] = before }))
  F.rename("lua/a/b.lua", "lua/a/c.lua")
  return F.read(dir .. "/x.lua")
end

describe("bytes", function()
  after_each(F.done)

  it("keeps CRLF, a missing last newline, a BOM and invalid UTF-8", function()
    for _, text in ipairs({
      'local x\r\nrequire("%s")\r\n',
      'local x\nrequire("%s")',
      'local x\nrequire("%s")\n\n\n',
      '\239\187\191require("%s")\n',
      's = "\252\255"\nrequire("%s")\r\nlocal y\n',
    }) do
      assert.equals(text:format("a.c"), after(text:format("a.b")))
    end
  end)

  it("keeps the old text when the disk is full", function()
    local text = ('require("a.b")\n'):rep(50)
    local dir = F.project(vim.tbl_extend("force", LUA, { ["x.lua"] = text }))
    local write, calls = uv.fs_write, 0
    uv.fs_write = function(fd, data, offset)
      calls = calls + 1
      if calls == 1 then
        return write(fd, data:sub(1, 100), offset) -- what a full disk does: a short write
      end
      return write(fd, data, offset)
    end
    F.rename("lua/a/b.lua", "lua/a/a/longer.lua")
    uv.fs_write = write
    assert.is_true(calls > 0)
    assert.equals(text, F.read(dir .. "/x.lua"))
  end)

  it("keeps a hard link and the mode", function()
    if vim.fn.has("win32") == 1 then
      print("n/a  hard links and modes need a POSIX file system")
      return
    end
    local dir = F.project(vim.tbl_extend("force", LUA, { ["real/x.lua"] = 'require("a.b")\n' }))
    assert(uv.fs_chmod(dir .. "/real/x.lua", 384))
    assert(uv.fs_link(dir .. "/real/x.lua", dir .. "/hard.lua"))
    F.rename("lua/a/b.lua", "lua/a/c.lua")
    assert.equals('require("a.c")\n', F.read(dir .. "/real/x.lua"))
    assert.equals('require("a.c")\n', F.read(dir .. "/hard.lua"))
    assert.equals(384, uv.fs_stat(dir .. "/real/x.lua").mode % 512)
  end)
end)
