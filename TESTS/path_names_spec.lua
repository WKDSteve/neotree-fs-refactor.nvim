---@diagnostic disable: undefined-global
-- TESTS/path_names_spec.lua -- files and directories whose real name looks like something to expand.
--
-- Next to each of them lies a decoy: what the name would be with the variable resolved.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")
local uv = vim.uv or vim.loop

local REF = 'require("a.b")\n'
local NEW = 'require("a.c")\n'
local VAR = "NEOTREE_FS_REFACTOR_TEST"
local NAME = "$" .. VAR

local refactor = require("neotree-fs-refactor.core.refactor")

---@param opts table|nil
local function config(opts)
  return require("neotree-fs-refactor.config").setup(opts)
end

---lua/a/b.lua of the directory `at` becomes lua/a/c.lua, seen from the project `cwd`.
---@param at string
---@param cwd string
---@param opts table|nil
local function rename(at, cwd, opts)
  local old, new = at .. "/lua/a/b.lua", at .. "/lua/a/c.lua"
  assert(uv.fs_rename(old, new))
  refactor.rename_references(old, new, config(opts), cwd)
end

describe("a directory named like a variable", function()
  before_each(function()
    vim.env[VAR] = "decoy"
  end)
  after_each(function()
    vim.env[VAR] = nil
    F.done()
  end)

  it("is updated while a file of the resolved name is open", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", [NAME .. "/x.lua"] = REF, ["decoy/x.lua"] = REF })
    local decoy = F.open(dir .. "/decoy/x.lua")
    rename(dir, dir)
    assert.equals(NEW, F.read(dir .. "/" .. NAME .. "/x.lua"))
    assert.equals('require("a.c")', F.text(decoy))
  end)

  it("does not pass its changes on to a file opened during the preview", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", [NAME .. "/x.lua"] = REF })
    local old, new = dir .. "/lua/a/b.lua", dir .. "/lua/a/c.lua"
    assert(uv.fs_rename(old, new))
    local conf = config({ auto_save = true })
    local plan = refactor.plan(old, new, conf, dir)
    F.write(dir .. "/decoy/x.lua", REF)
    F.open(dir .. "/decoy/x.lua")
    refactor.apply(plan, conf)
    assert.equals(REF, F.read(dir .. "/decoy/x.lua"))
    assert.equals(NEW, F.read(dir .. "/" .. NAME .. "/x.lua"))
  end)

  it("is another project than the one of the resolved name", function()
    for _, pair in ipairs({ { NAME, "decoy" }, { "decoy", NAME } }) do
      local dir = F.project({
        [NAME .. "/lua/a/b.lua"] = "",
        [NAME .. "/x.lua"] = REF,
        ["decoy/lua/a/b.lua"] = "",
        ["decoy/x.lua"] = REF,
      })
      local at, cwd = dir .. "/" .. pair[1], dir .. "/" .. pair[2]
      rename(at, cwd)
      assert.equals(REF, F.read(at .. "/x.lua"))
      assert.equals(REF, F.read(cwd .. "/x.lua"))

      F.messages = {}
      refactor.delete_references(at .. "/lua/a/b.lua", config(), cwd)
      assert.equals("", F.said())
    end
  end)

  it("is told apart with Windows paths, too", function()
    local scanner = require("neotree-fs-refactor.utils.scanner")
    local normalize, realpath, find =
      vim.fs.normalize, uv.fs_realpath, scanner.find_files_with_references
    F.project({})
    vim.fs.normalize = function(path, opts)
      return normalize(path, vim.tbl_extend("force", opts or {}, { win = true }))
    end
    uv.fs_realpath = function() end
    scanner.find_files_with_references = function()
      return {}
    end
    local ok, err = pcall(function()
      local function plan(path, cwd)
        F.messages = {}
        local old =
          refactor.plan(path .. "\\lua\\a.lua", path .. "\\lua\\b.lua", config(), cwd).old_path
        return old, F.said():find("outside of the working directory", 1, true) == nil
      end
      local _, inside = plan("C:\\t\\" .. NAME, "c:\\t\\decoy")
      assert.is_false(inside)
      local old
      old, inside = plan("C:\\t\\" .. NAME, "c:/t/" .. NAME)
      assert.is_true(inside)
      assert.equals("c:/t/" .. NAME .. "/lua/a.lua", old)
      _, inside = plan("\\\\srv\\share\\" .. NAME, "//srv/share/" .. NAME)
      assert.is_true(inside)
    end)
    vim.fs.normalize, uv.fs_realpath, scanner.find_files_with_references = normalize, realpath, find
    assert(ok, err)
  end)
end)

describe("special characters in a name", function()
  after_each(F.done)

  for _, name in ipairs({ NAME, "~x", "~", "%", "#", "a b", "[ab]" }) do
    it(("are only characters: %s"):format(name), function()
      local dir = F.project({
        ["lua/a/b.lua"] = "",
        [name .. "/x.lua"] = REF,
        [name .. "/open.lua"] = REF,
        ["lua/" .. name .. "/m.lua"] = "",
        ["m.lua"] = ('require("%s.m") require("a.m")\n'):format(name),
      })
      local buf = F.open(dir .. "/" .. name .. "/open.lua")
      vim.bo[buf].filetype = "lua"
      rename(dir, dir, { auto_save = true })
      assert.equals(NEW, F.read(dir .. "/" .. name .. "/x.lua"))
      assert.equals(NEW, F.read(dir .. "/" .. name .. "/open.lua"))

      F.rename("lua/" .. name, "lua/zz")
      assert.equals('require("zz.m") require("a.m")\n', F.read(dir .. "/m.lua"))
      F.rename("lua/zz", "lua/" .. name)
      assert.equals(('require("%s.m") require("a.m")\n'):format(name), F.read(dir .. "/m.lua"))
    end)
  end
end)
