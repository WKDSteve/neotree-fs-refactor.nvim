---@diagnostic disable: undefined-global
-- TESTS/scan_spec.lua -- which files on disk the plugin looks at and changes.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

local REF = 'local b = require("a.b")\n'
local NEW = 'local b = require("a.c")\n'

-- Both scanners have to agree: ripgrep, and the directory walk used without it.
local SCANNERS = vim.fn.executable("rg") == 1 and { "rg", "walk" } or { "walk" }

---Run `fn` once per scanner.
---@param fn fun(scanner: string)
local function each_scanner(fn)
  local real = vim.fn.executable
  for _, scanner in ipairs(SCANNERS) do
    if scanner == "walk" then
      vim.fn.executable = function(name)
        return name == "rg" and 0 or real(name)
      end
    end
    local ok, err = pcall(fn, scanner)
    vim.fn.executable = real
    if not ok then
      error(scanner .. ": " .. tostring(err), 0)
    end
  end
end

describe("project scan", function()
  after_each(F.done)

  it("leaves a language alone that file_types switches off", function()
    each_scanner(function(scanner)
      local dir = F.project({ ["lua/a/b.lua"] = "return {}\n", ["x.lua"] = REF })
      F.rename("lua/a/b.lua", "lua/a/c.lua", { file_types = { lua = false } })
      assert.equals(REF, F.read(dir .. "/x.lua"), scanner)
    end)
  end)

  it("leaves alone what ignore_patterns names", function()
    local cases = {
      { "vendor/**", "vendor/deep/x.lua" },
      { "vendor", "sub/vendor/x.lua" },
      { "**/vendor/", "sub/vendor/x.lua" },
      { "*.gen.lua", "sub/x.gen.lua" },
      { "sub/*.lua", "sub/x.lua" },
    }
    each_scanner(function(scanner)
      for _, case in ipairs(cases) do
        local pattern, path = case[1], case[2]
        local dir = F.project({
          ["lua/a/b.lua"] = "",
          [path] = REF,
          ["x.lua"] = REF,
          ["other/vendored.lua"] = REF,
        })
        F.rename("lua/a/b.lua", "lua/a/c.lua", { ignore_patterns = { pattern } })
        assert.equals(REF, F.read(dir .. "/" .. path), scanner .. " " .. pattern)
        assert.equals(NEW, F.read(dir .. "/x.lua"), scanner .. " " .. pattern)
        assert.equals(NEW, F.read(dir .. "/other/vendored.lua"), scanner .. " " .. pattern)
      end
    end)
  end)

  it("leaves an ignored file alone in an open buffer, too", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["vendor/x.lua"] = REF })
    local buf = F.open(dir .. "/vendor/x.lua")
    vim.bo[buf].filetype = "lua"
    F.rename("lua/a/b.lua", "lua/a/c.lua", { ignore_patterns = { "vendor/**" } })
    assert.equals('local b = require("a.b")', F.text(buf))
  end)

  it("never enters node_modules, however deep", function()
    each_scanner(function(scanner)
      local text = 'import a from "../../../u"\n'
      local dir = F.project({
        ["u.ts"] = "",
        ["pkg/node_modules/q/x.ts"] = text,
        ["x.ts"] = 'import a from "./u"\n',
      })
      F.rename("u.ts", "v.ts")
      assert.equals(text, F.read(dir .. "/pkg/node_modules/q/x.ts"), scanner)
      assert.equals('import a from "./v"\n', F.read(dir .. "/x.ts"), scanner)
    end)
  end)

  it("takes only a build or dist in the project root for build output", function()
    each_scanner(function(scanner)
      for _, name in ipairs({ "build", "dist" }) do
        local dir = F.project({
          ["lua/a/b.lua"] = "",
          [name .. "/x.lua"] = REF,
          ["lua/a/" .. name .. "/x.lua"] = REF,
          ["pkg/node_modules/q/" .. name .. "/x.lua"] = REF,
        })
        F.rename("lua/a/b.lua", "lua/a/c.lua")
        assert.equals(REF, F.read(dir .. "/" .. name .. "/x.lua"), scanner .. " " .. name)
        assert.equals(NEW, F.read(dir .. "/lua/a/" .. name .. "/x.lua"), scanner .. " " .. name)
        assert.equals(
          REF,
          F.read(dir .. "/pkg/node_modules/q/" .. name .. "/x.lua"),
          scanner .. " " .. name
        )
      end
    end)
  end)

  it("counts that from the project, not from a later working directory", function()
    each_scanner(function(scanner)
      local dir =
        F.project({ ["lua/a/b.lua"] = "", ["build/x.lua"] = REF, ["lua/build/x.lua"] = REF })
      assert(vim.uv.fs_rename(dir .. "/lua/a/b.lua", dir .. "/lua/a/c.lua"))
      vim.fn.chdir(dir .. "/lua")
      local config = require("neotree-fs-refactor.config").setup({ ignore_patterns = {} })
      local refactor = require("neotree-fs-refactor.core.refactor")
      refactor.rename_references(dir .. "/lua/a/b.lua", dir .. "/lua/a/c.lua", config, dir)
      assert.equals(REF, F.read(dir .. "/build/x.lua"), scanner)
      assert.equals(NEW, F.read(dir .. "/lua/build/x.lua"), scanner)
    end)
  end)

  it("has the same rule for open buffers", function()
    local paths =
      { ["build/x.lua"] = REF, ["lua/a/build/x.lua"] = NEW, ["pkg/node_modules/q/x.lua"] = REF }
    local files = { ["lua/a/b.lua"] = "" }
    for path in pairs(paths) do
      files[path] = REF
    end
    local dir = F.project(files)
    local bufs = {}
    for path in pairs(paths) do
      bufs[path] = F.open(dir .. "/" .. path)
    end
    F.rename("lua/a/b.lua", "lua/a/c.lua", { ignore_patterns = {} })
    for path, expected in pairs(paths) do
      assert.equals(expected, F.text(bufs[path]) .. "\n", path)
    end
  end)

  it("skips files larger than max_file_size", function()
    each_scanner(function(scanner)
      local big = REF .. ("-- x\n"):rep(100)
      local dir = F.project({ ["lua/a/b.lua"] = "", ["big.lua"] = big, ["x.lua"] = REF })
      F.rename("lua/a/b.lua", "lua/a/c.lua", { max_file_size = 200 })
      assert.equals(big, F.read(dir .. "/big.lua"), scanner)
      assert.equals(NEW, F.read(dir .. "/x.lua"), scanner)
    end)
  end)

  it("uses what ripgrep found although it could not read everything", function()
    if #SCANNERS == 1 then
      print("n/a  ripgrep is not installed")
      return
    end
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local system = vim.system
    vim.system = function(cmd, opts)
      local result = system(cmd, opts):wait()
      -- what it answers for a project with one directory it may not enter
      result.code, result.stderr = 2, "rg: ./secret: Permission denied (os error 13)\n"
      return {
        wait = function()
          return result
        end,
      }
    end
    F.rename("lua/a/b.lua", "lua/a/c.lua")
    vim.system = system
    assert.equals(NEW, F.read(dir .. "/x.lua"))
    assert.is_true(F.said():find("Permission denied", 1, true) ~= nil, F.said())
  end)

  it("does not leave the project through a symbolic link", function()
    each_scanner(function(scanner)
      local outside = F.dir({ ["x.lua"] = REF })
      local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
      if not vim.uv.fs_symlink(outside, dir .. "/link", { dir = true }) then
        print("n/a  this user may not create symbolic links")
        return
      end
      F.rename("lua/a/b.lua", "lua/a/c.lua")
      assert.equals(REF, F.read(outside .. "/x.lua"), scanner)
      assert.equals(NEW, F.read(dir .. "/x.lua"), scanner)
    end)
  end)

  it("finds references to a directory whose name looks like a filetype", function()
    each_scanner(function(scanner)
      local dir = F.project({ ["lua/a/tags/b.lua"] = "", ["x.lua"] = 'require("a.tags.b")\n' })
      F.rename("lua/a/tags", "lua/a/labels")
      assert.equals('require("a.labels.b")\n', F.read(dir .. "/x.lua"), scanner)
    end)
  end)

  it("leaves the project alone when a file of another one is renamed", function()
    each_scanner(function(scanner)
      local other = F.dir({ ["lua/a/b.lua"] = "" })
      local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
      F.rename(other .. "/lua/a/b.lua", other .. "/lua/a/c.lua")
      assert.equals(REF, F.read(dir .. "/x.lua"), scanner)
      assert.is_true(F.said():find("outside of the working directory", 1, true) ~= nil, F.said())
      F.rename(other .. "/lua/a/c.lua", other .. "/lua/a/b.lua.bak")
      assert.is_nil(F.said():find("still reference", 1, true))
    end)
  end)

  it("takes a path through a symbolic link for the file it leads to", function()
    local dir = F.project({
      ["lua/a/b.lua"] = "",
      ["x.lua"] = REF,
      ["x.ts"] = 'import "./u"\n',
      ["u.ts"] = "",
    })
    local link = F.dir({}) .. "/link"
    if not vim.uv.fs_symlink(dir, link, { dir = true }) then
      print("n/a  this user may not create symbolic links")
      return
    end
    F.rename(link .. "/lua/a/b.lua", link .. "/lua/a/c.lua")
    F.rename(link .. "/u.ts", link .. "/v.ts")
    assert.equals(NEW, F.read(dir .. "/x.lua"))
    assert.equals('import "./v"\n', F.read(dir .. "/x.ts"))
  end)

  it("finds imports of a directory when its index file moves", function()
    each_scanner(function(scanner)
      local dir =
        F.project({ ["ui/button/index.tsx"] = "", ["x.ts"] = 'import a from "./ui/button"\n' })
      F.rename("ui/button/index.tsx", "ui/knob/index.tsx")
      assert.equals('import a from "./ui/knob"\n', F.read(dir .. "/x.ts"), scanner)
    end)
  end)
end)
