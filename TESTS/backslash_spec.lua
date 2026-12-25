---@diagnostic disable: undefined-global
-- TESTS/backslash_spec.lua -- a backslash is a separator on Windows and part of a name elsewhere.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")
local uv = vim.uv or vim.loop

local REF = 'require("a.b")\n'
local NEW = 'require("a.c")\n'

---@param opts table|nil
local function config(opts)
  return require("neotree-fs-refactor.config").setup(opts)
end

---@return string said as it is: F.said() turns every "\" into "/"
local function said()
  return table.concat(F.messages, "\n")
end

---Delete `path` of the project `dir`; what was warned about.
---@param dir string
---@param path string
---@return string
local function delete(dir, path)
  F.messages = {}
  assert(uv.fs_unlink(dir .. "/" .. path))
  require("neotree-fs-refactor.core.refactor").delete_references(dir .. "/" .. path, config())
  return said()
end

---Run `fn` with ripgrep and with the directory walk.
---@param fn fun(scanner: string)
local function each_scanner(fn)
  local real = vim.fn.executable
  for _, scanner in ipairs(real("rg") == 1 and { "rg", "walk" } or { "walk" }) do
    vim.fn.executable = function(name)
      return name == "rg" and scanner == "walk" and 0 or real(name)
    end
    local ok, err = pcall(fn, scanner)
    vim.fn.executable = real
    if not ok then
      error(scanner .. ": " .. tostring(err), 0)
    end
  end
end

describe("a backslash in a name", function()
  after_each(F.done)

  ---@param name string
  ---@param fn fun(scanner: string)
  local function posix(name, fn)
    it(name, function()
      if vim.fn.has("win32") == 1 then
        print("n/a  a name cannot contain a backslash on Windows")
        return
      end
      each_scanner(fn)
    end)
  end

  posix("is not the file in the directory: rename, move, delete", function(scanner)
    local files = {
      ["lua/a\\b.lua"] = "",
      ["lua/a/b.lua"] = "decoy",
      ["x.lua"] = REF,
      ["a\\u.ts"] = "",
      ["a/u.ts"] = "decoy",
      ["x.ts"] = 'import u from "./a/u"\n',
    }
    for _, to in ipairs({ "zz", "sub/zz" }) do
      local dir = F.project(files)
      F.rename("lua/a\\b.lua", "lua/" .. to .. ".lua")
      F.rename("a\\u.ts", to .. ".ts")
      assert.equals(REF, F.read(dir .. "/x.lua"), scanner)
      assert.equals(files["x.ts"], F.read(dir .. "/x.ts"), scanner)
      assert.equals("decoy", F.read(dir .. "/lua/a/b.lua"), scanner)
    end
    local dir = F.project(files)
    assert.equals("", delete(dir, "lua/a\\b.lua"), scanner)
    assert.equals("", delete(dir, "a\\u.ts"), scanner)
    assert.is_true(delete(dir, "lua/a/b.lua"):find("1 file(s)", 1, true) ~= nil, scanner)
  end)

  posix("of a directory is not the path to another one", function(scanner)
    local ref = 'require("a.b.m")\n'
    local dir = F.project({ ["lua/a\\b/m.lua"] = "", ["lua/a/b/m.lua"] = "", ["x.lua"] = ref })
    F.rename("lua/a\\b", "lua/zz")
    assert.equals(ref, F.read(dir .. "/x.lua"), scanner)
  end)

  posix("does not keep the references in the file from being updated", function(scanner)
    local dir = F.project({
      ["lua/a/b.lua"] = "",
      ["foo\\x.lua"] = REF,
      ["foo/x.lua"] = REF,
      ["bar\\baz/x.ts"] = 'import u from "../u"\n',
      ["u.ts"] = "",
    })
    F.rename("lua/a/b.lua", "lua/a/c.lua", { ignore_patterns = { "foo/" } })
    assert.equals(NEW, F.read(dir .. "/foo\\x.lua"), scanner)
    assert.equals(REF, F.read(dir .. "/foo/x.lua"), scanner)
    F.rename("u.ts", "v.ts")
    assert.equals('import u from "../v"\n', F.read(dir .. "/bar\\baz/x.ts"), scanner)
    assert.is_nil(said():find("Not updated", 1, true), scanner)
  end)

  posix("of the project is not the path to another one", function(scanner)
    local dir = F.project({
      ["p\\q/lua/a/b.lua"] = "",
      ["p\\q/x.lua"] = REF,
      ["p/q/lua/a/b.lua"] = "",
      ["p/q/x.lua"] = REF,
    })
    local root = dir .. "/p\\q"
    assert(uv.fs_rename(root .. "/lua/a/b.lua", root .. "/lua/a/c.lua"))
    require("neotree-fs-refactor.core.refactor").rename_references(
      root .. "/lua/a/b.lua",
      root .. "/lua/a/c.lua",
      config(),
      root
    )
    assert.equals(NEW, F.read(root .. "/x.lua"), scanner)
    assert.equals(REF, F.read(dir .. "/p/q/x.lua"), scanner)
  end)

  posix("is not written into a reference, but warned about", function(scanner)
    local import = 'import u from "./u"\n'
    local dir =
      F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF, ["u.ts"] = "", ["x.ts"] = import })
    F.rename("lua/a/b.lua", "lua/a\\b.lua")
    assert.equals(REF, F.read(dir .. "/x.lua"), scanner)
    assert.is_true(said():find("its new path cannot be required", 1, true) ~= nil, scanner)
    F.messages = {}
    F.rename("u.ts", "a\\u.ts")
    assert.equals(import, F.read(dir .. "/x.ts"), scanner)
    assert.is_true(said():find("its new path cannot be required", 1, true) ~= nil, scanner)
  end)
end)

describe("a backslash on Windows", function()
  after_each(F.done)

  it("is a separator, also mixed with slashes", function()
    F.on("windows", function()
      local path = require("neotree-fs-refactor.utils.path")
      local scanner = require("neotree-fs-refactor.utils.scanner")
      assert.equals("a.b", path.require_name("C:\\p/lua\\a/b.lua", false))
      assert.equals("a.b", path.path_to_python_module("C:\\p\\a/b.py", "C:/p"))
      assert.equals("../u", path.to_relative_import("C:/p/u.ts", "C:\\p\\src"))
      assert.equals("C:/p/src", path.parent("C:\\p/src\\x.ts"))
      assert.equals("x.ts", path.filename("C:\\p/src\\x.ts"))
      assert.is_true(path.equals("C:\\P\\x.lua", "c:/p/x.lua"))
      local conf = { ignore_patterns = { "vendor/**" } }
      assert.is_true(scanner.is_ignored("C:\\p", "C:/p\\vendor\\x.lua", conf))
      assert.is_false(scanner.is_ignored("C:\\p", "C:/p\\src\\x.lua", conf))
    end)
  end)

  it("in the name of a buffer finds its references", function()
    F.project({})
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, "x.ts")
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'import u from "../u"' })
    vim.bo[buf].filetype = "typescript"
    local get_name, realpath = vim.api.nvim_buf_get_name, uv.fs_realpath
    vim.api.nvim_buf_get_name = function(b)
      return b == buf and "C:\\p\\src\\x.ts" or get_name(b)
    end
    uv.fs_realpath = function() end
    local ok, err = pcall(F.on, "windows", function()
      require("neotree-fs-refactor.utils.scanner").find_files_with_references = function()
        return { "C:/p/src/x.ts" } -- open, so it is not read from the disk
      end
      local refactor = require("neotree-fs-refactor.core.refactor")
      local plan = refactor.plan("C:/p\\u.ts", "C:\\p/v.ts", config(), "C:\\p")
      assert.equals("C:/p/u.ts", plan.old_path)
      assert.equals(1, #plan.entries)
      assert.equals("C:\\p\\src\\x.ts", plan.entries[1].path)
      assert.equals('import u from "../v"', plan.entries[1].changes[1].new)
    end)
    vim.api.nvim_buf_get_name, uv.fs_realpath = get_name, realpath
    assert(ok, err)
    assert.equals("", F.said())
  end)
end)
