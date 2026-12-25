---@diagnostic disable: undefined-global
-- TESTS/lua_refs_spec.lua -- which require() calls a rename rewrites, and to what.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---x.lua with `before`, after renaming `old` to `new`.
---@param before string
---@param old string
---@param new string
---@param files table<string, string>|nil further files
---@return string after
local function after(before, old, new, files)
  local all = vim.tbl_extend("force", { ["x.lua"] = before .. "\n" }, files or {})
  if old:match("%.lua$") then
    all[old] = "return {}\n"
  end
  local dir = F.project(all)
  F.rename(old, new)
  return (F.read(dir .. "/x.lua"):gsub("\n$", ""))
end

describe("lua references", function()
  after_each(F.done)

  it("keep their quotes, also inside a string", function()
    assert.equals(
      [[map("<cmd>lua require('a.c').run()<CR>")]],
      after([[map("<cmd>lua require('a.b').run()<CR>")]], "lua/a/b.lua", "lua/a/c.lua")
    )
    assert.equals("require( 'a.c' )", after("require( 'a.b' )", "lua/a/b.lua", "lua/a/c.lua"))
  end)

  it("are rewritten once when the new name starts with the old one", function()
    assert.equals('require("foo.core")', after('require("foo")', "lua/foo.lua", "lua/foo/core.lua"))
  end)

  it("take the new name literally", function()
    assert.equals('require("a.b%1")', after('require("a.b")', "lua/a/b.lua", "lua/a/b%1.lua"))
    assert.equals('require("a.$x-y")', after('require("a.b")', "lua/a/b.lua", "lua/a/$x-y.lua"))
    assert.equals('require("a.c")', after('require("a.b%1")', "lua/a/b%1.lua", "lua/a/c.lua"))
  end)

  it("are found without a space, without parentheses and with slashes", function()
    assert.equals('require"a.c"', after('require"a.b"', "lua/a/b.lua", "lua/a/c.lua"))
    assert.equals("require 'a.c'", after("require 'a.b'", "lua/a/b.lua", "lua/a/c.lua"))
    assert.equals('require("a/c")', after('require("a/b")', "lua/a/b.lua", "lua/a/c.lua"))
  end)

  it("follow a directory whatever the submodule is called", function()
    assert.equals(
      'require("z.b-c.d")',
      after('require("a.b-c.d")', "lua/a", "lua/z", { ["lua/a/b-c/d.lua"] = "" })
    )
  end)

  it("to a submodule stay when only the file beside the directory is renamed", function()
    local files = { ["lua/foo/sub.lua"] = "" }
    local line = 'require("foo"); require("foo.sub")'
    assert.equals(
      'require("bar"); require("foo.sub")',
      after(line, "lua/foo.lua", "lua/bar.lua", files)
    )
  end)

  it("to the file stay when only the directory beside it is renamed", function()
    local files = { ["lua/foo/sub.lua"] = "", ["lua/foo.lua"] = "" }
    local line = 'require("foo"); require("foo.sub")'
    assert.equals('require("foo"); require("bar.sub")', after(line, "lua/foo", "lua/bar", files))
  end)

  it("know that an init.lua goes by the name of its directory", function()
    local line = 'require("foo"); require("foo.init"); require("foo.sub")'
    assert.equals(
      'require("foo.core"); require("foo.core"); require("foo.sub")',
      after(line, "lua/foo/init.lua", "lua/foo/core.lua")
    )
    assert.equals(
      'require("bar"); require("bar.init"); require("foo.sub")',
      after(line, "lua/foo/init.lua", "lua/bar/init.lua")
    )
    assert.equals(
      'require("foo")',
      after('require("foo.core")', "lua/foo/core.lua", "lua/foo/init.lua")
    )
    assert.equals('require("foo")', after('require("foo")', "lua/foo.lua", "lua/foo/init.lua"))
    -- lua/foo.lua comes first: require("foo") is not the init.lua
    assert.equals(
      'require("foo")',
      after('require("foo")', "lua/foo/init.lua", "lua/foo/core.lua", { ["lua/foo.lua"] = "" })
    )
  end)

  it("stay, with a warning, when no require() can name the new path", function()
    for _, new in ipairs({ "attic/b.lua", "lua/a/b.lua.bak", "lua/a/b.old.lua", "lua/a.old/b.lua" }) do
      assert.equals('require("a.b")', after('require("a.b")', "lua/a/b.lua", new))
      assert.is_true(
        F.said():find("1 file(s) still reference lua/a/b.lua", 1, true) ~= nil,
        F.said()
      )
      assert.is_true(F.said():find("x.lua", 1, true) ~= nil, F.said())
    end
    assert.equals(
      'require("a.b")',
      after('require("a.b")', "lua/a", "lua/a.old", { ["lua/a/b.lua"] = "" })
    )
  end)

  it("are left alone when they name another module", function()
    for _, line in ipairs({
      'require("a.bc")',
      'require("xa.b")',
      'require("a-b")',
      'require("aXb")',
      'require("x.a.b")',
      'require("a.b" .. suffix)',
      'local s = "a.b"',
      [[requires("a.b")]],
    }) do
      assert.equals(line, after(line, "lua/a/b.lua", "lua/a/c.lua"))
    end
  end)
end)
