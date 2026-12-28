---@diagnostic disable: undefined-global
-- TESTS/directory_cascade_spec.lua -- renaming or moving a directory concerns the imports of what lies below it.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---@param files table<string, string>
---@param old string
---@param new string
---@param ref string
---@return string ref after the rename
local function after(files, old, new, ref)
  local dir = F.project(files)
  F.rename(old, new)
  return F.read(dir .. "/" .. ref)
end

describe("a renamed or moved directory, in scripts", function()
  after_each(F.done)

  local files = { ["ui/a.ts"] = "", ["ui/index.ts"] = "", ["ui/deep/b.js"] = "", ["ui2/a.ts"] = "" }

  ---@param spec string
  ---@param new string
  ---@param more table<string, string>|nil
  ---@return string
  local function specifier(spec, new, more)
    local all = vim.tbl_extend("force", files, more or {})
    all["x.ts"] = ('import a from "%s"\n'):format(spec)
    return (after(all, "ui", new, "x.ts"):match('"(.*)"'))
  end

  it("is followed by the imports of the files below it", function()
    assert.equals("./knobs/a", specifier("./ui/a", "knobs"))
    assert.equals("./knobs/deep/b", specifier("./ui/deep/b", "knobs"))
    assert.equals("./lib/ui/a", specifier("./ui/a", "lib/ui"))
  end)

  it("is followed however the import is written", function()
    assert.equals("./knobs/a.ts", specifier("./ui/a.ts", "knobs"))
    assert.equals("./knobs/a.js", specifier("./ui/a.js", "knobs"))
    assert.equals("./knobs/index", specifier("./ui/index", "knobs"))
    assert.equals("./knobs/index.js", specifier("./ui/index.js", "knobs"))
    assert.equals("./knobs/style.css", specifier("./ui/style.css", "knobs"))
    assert.equals("./knobs", specifier("./ui", "knobs"))
    assert.equals("./knobs/", specifier("./ui/", "knobs"))
  end)

  it("is followed by require(), import() and export", function()
    local all = vim.tbl_extend("force", files, {
      ["src/x.js"] = 'const a = require("../ui/a")\nawait import("../ui/a")\nexport * from "../ui/a"\n',
    })
    assert.equals(
      'const a = require("../knobs/a")\nawait import("../knobs/a")\nexport * from "../knobs/a"\n',
      after(all, "ui", "knobs", "src/x.js")
    )
  end)

  it("leaves a directory alone whose name only starts the same", function()
    assert.equals("./ui2/a", specifier("./ui2/a", "knobs"))
    assert.equals("./ui.css", specifier("./ui.css", "knobs"))
    assert.equals("ui/a", specifier("ui/a", "knobs"))
  end)

  it("leaves the import of a file beside it that has the name", function()
    assert.equals("./ui", specifier("./ui", "knobs", { ["ui.ts"] = "" }))
    assert.equals("./knobs/", specifier("./ui/", "knobs", { ["ui.ts"] = "" }))
    assert.equals("./knobs/a", specifier("./ui/a", "knobs", { ["ui.ts"] = "" }))
    assert.equals("./knobs", specifier("./ui", "knobs", { ["ui.mts"] = "" }))
  end)

  it("is not written into an import it would break", function()
    assert.equals("./ui/a", specifier("./ui/a", "it's"))
  end)

  it("is found by the scan without ripgrep, too", function()
    local executable = vim.fn.executable
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.executable = function(name)
      return name == "rg" and 0 or executable(name)
    end
    local ok, spec = pcall(specifier, "./ui/a", "knobs")
    vim.fn.executable = executable
    assert.is_true(ok, spec)
    assert.equals("./knobs/a", spec)
  end)
end)

describe("a renamed or moved directory, in python", function()
  after_each(F.done)

  local files = {
    ["pkg/__init__.py"] = "",
    ["pkg/old/__init__.py"] = "",
    ["pkg/old/a.py"] = "",
    ["pkg/old/deep/b.py"] = "",
    ["pkg/old2/a.py"] = "",
  }

  ---@param text string
  ---@param ref string|nil
  ---@param new string|nil
  ---@return string
  local function python(text, ref, new)
    ref = ref or "x.py"
    return after(vim.tbl_extend("force", files, { [ref] = text }), "pkg/old", new or "pkg/new", ref)
  end

  it("is followed by absolute imports", function()
    assert.equals("from pkg.new.a import f\n", python("from pkg.old.a import f\n"))
    assert.equals("from pkg.new import a\n", python("from pkg.old import a\n"))
    assert.equals("import os, pkg.new.deep.b as b\n", python("import os, pkg.old.deep.b as b\n"))
    assert.equals("import pkg.new.a\n", python("import pkg.old.a\n"))
    assert.equals("from lib.a import f\n", python("from pkg.old.a import f\n", nil, "lib"))
  end)

  it("is followed by relative imports", function()
    assert.equals("from .new.a import f\n", python("from .old.a import f\n", "pkg/x.py"))
    assert.equals("from ..new import a\n", python("from ..old import a\n", "pkg/sub/x.py"))
  end)

  it("leaves a directory alone whose name only starts the same", function()
    local text = "from pkg.old2.a import f\nimport pkg.old2.a, pkg.older\n"
    assert.equals(text, python(text))
    assert.equals("from .old2.a import f\n", python("from .old2.a import f\n", "pkg/x.py"))
  end)

  it("is not taken for a module of the standard library", function()
    local text = "import json\nfrom json import loads\nfrom json.decoder import JSONDecoder\n"
    assert.equals(text, after({ ["json/a.json"] = "", ["x.py"] = text }, "json", "data", "x.py"))
  end)

  it("is reported when no import can name the new path", function()
    assert.equals(
      "from pkg.old.a import f\n",
      python("from pkg.old.a import f\n", nil, "pkg/my-old")
    )
    assert.is_true(F.said():find("x.py", 1, true) ~= nil, F.said())
  end)
end)
