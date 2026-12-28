---@diagnostic disable: undefined-global
-- TESTS/delete_spec.lua -- the warning after a file was deleted.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")
local uv = vim.uv or vim.loop

---Delete `path` of a project with `files`.
---@param path string
---@param files table<string, string>
---@return string said
local function delete(path, files)
  local dir = F.project(vim.tbl_extend("force", { [path] = "" }, files))
  assert(uv.fs_unlink(dir .. "/" .. path))
  local config = require("neotree-fs-refactor.config").setup({})
  require("neotree-fs-refactor.core.refactor").delete_references(dir .. "/" .. path, config)
  for name, text in pairs(files) do
    assert.equals(text, F.read(dir .. "/" .. name))
  end
  return F.said()
end

describe("delete", function()
  after_each(F.done)

  it("counts files that require the module, not files with the word in them", function()
    assert.equals("", delete("lua/config.lua", { ["x.lua"] = 'local config = require("other.config")\n' }))
    assert.equals("", delete("util.ts", { ["x.ts"] = 'import a from "./utilities"\n' }))
    assert.equals("", delete("u.py", { ["x.py"] = "sum = 1\n" }))
  end)

  it("knows every form of a python import", function()
    for _, text in ipairs({
      "from . import u\n",
      "from .u import f\n",
      "from . import (\n  a,\n  u,\n)\n",
      "from p import u\n",
      "import p.u\n",
    }) do
      local said = delete("src/p/u.py", { ["src/p/x.py"] = text, ["src/p/a.py"] = "" })
      assert.is_true(said:find("1 file(s)", 1, true) ~= nil, text .. said)
    end
    for _, text in ipairs({ "from . import a, uu\n", "from .a import u\n", "from .uu import f\n" }) do
      assert.equals("", delete("src/p/u.py", { ["src/p/x.py"] = text, ["src/p/a.py"] = "" }))
    end
  end)

  it("names the files", function()
    local said = delete("lua/a/b.lua", { ["x.lua"] = 'require("a.b")\n', ["y.lua"] = "-- a.b\n", ["z.lua"] = 'require"a/b"\n' })
    assert.is_true(said:find("2 file(s) still reference", 1, true) ~= nil, said)
    assert.is_true(said:find("x.lua", 1, true) ~= nil, said)
    assert.is_true(said:find("z.lua", 1, true) ~= nil, said)
    assert.is_nil(said:find("y.lua", 1, true))
    assert.is_true(delete("u.ts", { ["x.ts"] = 'import a from "./u"\n' }):find("1 file(s)", 1, true) ~= nil)
    assert.is_true(delete("u.py", { ["x.py"] = "import u\n" }):find("1 file(s)", 1, true) ~= nil)
  end)
end)
