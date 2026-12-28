---@diagnostic disable: undefined-global
-- TESTS/own_imports_spec.lua -- a moved file keeps the targets of its own relative imports.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---@param files table<string, string>
---@param old string
---@param new string
---@param ref string|nil default: new
---@return string ref after the move
local function after(files, old, new, ref)
  local dir = F.project(files)
  F.rename(old, new)
  return F.read(dir .. "/" .. (ref or new))
end

describe("a moved script", function()
  after_each(F.done)

  ---@param spec string specifier in src/x.ts
  ---@param new string
  ---@param more table<string, string>|nil
  ---@return string
  local function specifier(spec, new, more)
    local files =
      { ["src/x.ts"] = ('import a from "%s"\n'):format(spec), ["src/y.ts"] = "", ["z.ts"] = "" }
    local text = after(vim.tbl_extend("force", files, more or {}), "src/x.ts", new)
    return (text:match('"(.*)"'))
  end

  it("still imports the same files", function()
    assert.equals("../y", specifier("./y", "src/sub/x.ts"))
    assert.equals("../../z", specifier("../z", "src/sub/x.ts"))
    assert.equals("./src/y", specifier("./y", "x.ts"))
    assert.equals("./z", specifier("../z", "x.ts"))
    assert.equals("../src/y.js", specifier("./y.js", "lib/x.ts"))
    assert.equals("../src/style.css", specifier("./style.css", "lib/x.ts"))
    assert.equals("../src", specifier(".", "lib/x.ts"))
    assert.equals("../src/", specifier("./", "lib/x.ts"))
  end)

  it("keeps the targets of require(), import() and export", function()
    assert.equals(
      'const a = require("../src/y")\nimport("../src/y")\nexport * from "../src/y"\nimport "../src/y"\n',
      after({
        ["src/y.js"] = "",
        ["src/x.js"] = 'const a = require("./y")\nimport("./y")\nexport * from "./y"\nimport "./y"\n',
      }, "src/x.js", "lib/x.js")
    )
  end)

  it("keeps what is not relative, and everything when only its name changes", function()
    assert.equals("react", specifier("react", "lib/x.ts"))
    assert.equals("@/y", specifier("@/y", "lib/x.ts"))
    assert.equals("./y", specifier("./y", "src/w.ts"))
    assert.equals("./../src/y", specifier("./../src/y", "src/w.ts"))
  end)

  it("does not name the directory when it means the file beside it", function()
    assert.equals("../y", specifier("./y", "src/y/x.ts"))
  end)

  it("keeps an import that already fits the new place", function()
    -- a language server was faster, or y.ts was moved in the same go
    assert.equals("../src/y", specifier("../src/y", "a/x.ts"))
    assert.equals("./w", specifier("./w", "lib/x.ts", { ["lib/w.ts"] = "" }))
  end)

  it("is updated in its buffer, with unsaved text", function()
    local dir = F.project({ ["src/x.ts"] = 'import a from "./y"\n', ["src/y.ts"] = "" })
    vim.fn.mkdir(dir .. "/lib", "p")
    assert(vim.uv.fs_rename(dir .. "/src/x.ts", dir .. "/lib/x.ts"))
    local buf = F.open(dir .. "/lib/x.ts")
    vim.api.nvim_buf_set_lines(buf, 0, 0, false, { "// unsaved" })
    local config = require("neotree-fs-refactor.config").setup({})
    require("neotree-fs-refactor.core.refactor").rename_references(
      dir .. "/src/x.ts",
      dir .. "/lib/x.ts",
      config
    )
    assert.equals('// unsaved\nimport a from "../src/y"', F.text(buf))
    assert.equals('import a from "./y"\n', F.read(dir .. "/lib/x.ts"))
  end)

  it("stays as it is in an ignored directory", function()
    assert.equals("./y", specifier("./y", "dist/x.ts"))
  end)
end)

describe("a moved python file", function()
  after_each(F.done)

  ---@param text string pkg/x.py
  ---@param new string
  ---@return string
  local function python(text, new)
    return after({
      ["pkg/__init__.py"] = "",
      ["pkg/x.py"] = text,
      ["pkg/y.py"] = "",
      ["pkg/sub/__init__.py"] = "",
      ["pkg/sub/z.py"] = "",
      ["top/__init__.py"] = "",
    }, "pkg/x.py", new)
  end

  it("still imports the same modules", function()
    assert.equals(
      "from .. import y\nfrom ..y import f\nfrom .z import g\n",
      python("from . import y\nfrom .y import f\nfrom .sub.z import g\n", "pkg/sub/x.py")
    )
  end)

  it("imports by the absolute name when no package holds both", function()
    assert.equals(
      "from pkg import y\nfrom pkg.y import f\n",
      python("from . import y\nfrom .y import f\n", "top/x.py")
    )
  end)

  it("stays relative in a project without any __init__.py", function()
    assert.equals(
      "from ..a.y import f\nfrom ..a import y\n",
      after({
        ["app/a/x.py"] = "from .y import f\nfrom . import y\n",
        ["app/a/y.py"] = "",
        ["app/b/z.py"] = "",
      }, "app/a/x.py", "app/b/x.py")
    )
  end)

  it("takes the absolute name from the outermost package", function()
    assert.equals(
      "from a.y import f\n",
      after({
        ["src/a/__init__.py"] = "",
        ["src/a/x.py"] = "from .y import f\n",
        ["src/a/y.py"] = "",
        ["src/b/__init__.py"] = "",
      }, "src/a/x.py", "src/b/x.py")
    )
  end)

  it("keeps absolute imports, and everything when only its name changes", function()
    assert.equals(
      "import os\nfrom pkg.y import f\n",
      python("import os\nfrom pkg.y import f\n", "top/x.py")
    )
    assert.equals("from .y import f\n", python("from .y import f\n", "pkg/w.py"))
  end)

  it("is followed by relative imports of it", function()
    local files = {
      ["pkg/__init__.py"] = "",
      ["pkg/u.py"] = "",
      ["pkg/x.py"] = "from .u import f\nfrom .uu import g\n",
    }
    assert.equals(
      "from .sub.v import f\nfrom .uu import g\n",
      after(files, "pkg/u.py", "pkg/sub/v.py", "pkg/x.py")
    )
  end)
end)

describe("a python module that shares its name", function()
  after_each(F.done)

  it("stays where the package of that name is meant", function()
    local text = "from .u import f\n"
    local files = { ["p/__init__.py"] = "", ["p/u.py"] = "", ["p/x.py"] = text }
    files["p/u/__init__.py"] = ""
    assert.equals(text, after(files, "p/u.py", "p/v.py", "p/x.py"))
  end)

  it("is meant before a plain directory of that name", function()
    local text = "from .u import f\nfrom .u.a import g\n"
    local files = { ["p/__init__.py"] = "", ["p/u.py"] = "", ["p/u/a.py"] = "", ["p/x.py"] = text }
    assert.equals("from .u import f\nfrom .v.a import g\n", after(files, "p/u", "p/v", "p/x.py"))
  end)

  it("is named from its directory when the file moves into the one beside it", function()
    local files = { ["p/__init__.py"] = "", ["p/u.py"] = "", ["p/x.py"] = "from .u import f\n" }
    files["p/u/a.py"] = ""
    assert.equals("from ..u import f\n", after(files, "p/x.py", "p/u/x.py"))
  end)

  it("stays beside an __init__.py that moves alone", function()
    local files = { ["p/__init__.py"] = "from . import m\nfrom .m import f\n", ["p/m.py"] = "" }
    assert.equals(
      "from p import m\nfrom p.m import f\n",
      after(files, "p/__init__.py", "q/__init__.py")
    )
  end)
end)

describe("a moved directory", function()
  after_each(F.done)

  it("keeps the imports between its scripts and updates those out of it", function()
    local files = {
      ["src/ui/a.ts"] = 'import b from "./deep/b"\nimport z from "../z"\n',
      ["src/ui/deep/b.ts"] = 'import a from "../a"\nimport u from ".."\nimport z from "../../z.js"\n',
      ["src/z.ts"] = "",
    }
    local dir = F.project(files)
    F.rename("src/ui", "lib/x/ui")
    assert.equals(
      'import b from "./deep/b"\nimport z from "../../../src/z"\n',
      F.read(dir .. "/lib/x/ui/a.ts")
    )
    assert.equals(
      'import a from "../a"\nimport u from ".."\nimport z from "../../../../src/z.js"\n',
      F.read(dir .. "/lib/x/ui/deep/b.ts")
    )
  end)

  it("keeps the imports between its python modules and updates those out of it", function()
    local files = {
      ["pkg/__init__.py"] = "",
      ["pkg/z.py"] = "",
      ["pkg/in/__init__.py"] = "",
      ["pkg/old/__init__.py"] = "",
      ["pkg/old/a.py"] = "from . import b\nfrom .b import f\nfrom ..z import g\n",
      ["pkg/old/b.py"] = "",
    }
    local dir = F.project(files)
    F.rename("pkg/old", "pkg/in/old")
    assert.equals(
      "from . import b\nfrom .b import f\nfrom ...z import g\n",
      F.read(dir .. "/pkg/in/old/a.py")
    )
  end)

  it("updates an import inside of it that goes through its own name", function()
    local dir = F.project({ ["ui/a.ts"] = 'import b from "../ui/b"\n', ["ui/b.ts"] = "" })
    F.rename("ui", "knobs")
    assert.equals('import b from "./b"\n', F.read(dir .. "/knobs/a.ts"))
  end)

  it("leaves a buffer that still has the old name with the text of the moved file", function()
    local dir = F.project({
      ["src/ui/a.ts"] = 'import b from "./b"\nimport z from "../z"\n',
      ["src/ui/b.ts"] = "",
      ["src/z.ts"] = "",
    })
    local buf = F.open(dir .. "/src/ui/a.ts")
    F.rename("src/ui", "ui")
    assert.equals('import b from "./b"\nimport z from "../src/z"', F.text(buf))
    assert.equals('import b from "./b"\nimport z from "../src/z"\n', F.read(dir .. "/ui/a.ts"))
  end)
end)
