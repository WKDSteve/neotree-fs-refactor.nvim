---@diagnostic disable: undefined-global
-- TESTS/python_from_spec.lua -- "from pkg import mod" follows when mod itself is renamed or moved.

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

---@param text string
---@param new string New place of pkg/mod.py
---@param ref string|nil default: pkg/x.py
---@param more table<string, string>|nil
---@return string
local function python(text, new, ref, more)
  ref = ref or "pkg/x.py"
  local files = {
    ["pkg/__init__.py"] = "",
    ["pkg/mod.py"] = "",
    ["pkg/a.py"] = "",
    ["pkg/sub/__init__.py"] = "",
    ["top/__init__.py"] = "",
    [ref] = text,
  }
  return after(vim.tbl_extend("force", files, more or {}), "pkg/mod.py", new, ref)
end

describe("a python module imported by name from its package", function()
  after_each(F.done)

  it("is renamed where it stands and keeps the name the file uses", function()
    assert.equals("from . import new as mod\n", python("from . import mod\n", "pkg/new.py"))
    assert.equals(
      "from pkg import new as mod\n",
      python("from pkg import mod\n", "pkg/new.py", "x.py")
    )
    assert.equals(
      "from .. import new as mod\n",
      python("from .. import mod\n", "pkg/new.py", "pkg/sub/x.py")
    )
    assert.equals("from . import new as m\n", python("from . import mod as m\n", "pkg/new.py"))
  end)

  it("leaves the other names, the parentheses and the comment", function()
    assert.equals(
      "    from . import (a, new as mod, b as c)  # mod\r\n",
      python("    from . import (a, mod, b as c)  # mod\r\n", "pkg/new.py")
    )
    assert.equals(
      "from . import (new as mod,\n  a)\n",
      python("from . import (mod,\n  a)\n", "pkg/new.py")
    )
    assert.equals(
      "from .a import mod; from . import new as mod; mod.f()\n",
      python("from .a import mod; from . import mod; mod.f()\n", "pkg/new.py")
    )
  end)

  it("gets a statement of its own in another package", function()
    assert.equals("from .sub import mod\n", python("from . import mod\n", "pkg/sub/mod.py"))
    assert.equals("from top import mod\n", python("from pkg import mod\n", "top/mod.py", "x.py"))
    assert.equals("from top import mod\n", python("from . import mod\n", "top/mod.py"))
    assert.equals(
      "from . import mod\n",
      python("from .. import mod\n", "pkg/sub/mod.py", "pkg/sub/x.py")
    )
    assert.equals("import mod\n", python("from pkg import mod\n", "mod.py", "x.py"))
    assert.equals(
      "from .sub import mod  # a\r\n",
      python("from . import mod  # a\r\n", "pkg/sub/mod.py")
    )
    assert.equals(
      "from . import a, b as c; from .sub import new as mod  # mod\r\n",
      python("from . import a, mod, b as c  # mod\r\n", "pkg/sub/new.py")
    )
    assert.equals(
      "from . import (a); from .sub import mod\n",
      python("from . import (mod, a)\n", "pkg/sub/mod.py")
    )
    assert.equals(
      "from .sub import mod; mod.f()\n",
      python("from . import mod; mod.f()\n", "pkg/sub/mod.py")
    )
  end)

  it("is renamed in the further lines of a list", function()
    assert.equals(
      "from . import (  # mod\n    a,\n\n    new as mod,  # mod\n    mod2,\n)\nmod, a\n",
      python(
        "from . import (  # mod\n    a,\n\n    mod,  # mod\n    mod2,\n)\nmod, a\n",
        "pkg/new.py"
      )
    )
    assert.equals(
      "from . import a, \\\r\n  new as mod\r\nmod, a\r\n",
      python("from . import a, \\\r\n  mod\r\nmod, a\r\n", "pkg/new.py")
    )
    assert.equals(
      "from .sub import (\n  mod)\nfrom . import new as mod\n",
      python("from .sub import (\n  mod)\nfrom . import mod\n", "pkg/new.py")
    )
  end)

  it("is reported when the statement goes on below", function()
    for _, text in ipairs({
      "from . import (mod,\n  a)\n",
      "from . import mod, \\\n  a\n",
      "from . import (\n  a,\n  mod)\n",
      "from . import (\n  mod\n)\n",
      "from . import a, \\\n  mod\n",
    }) do
      assert.equals(text, python(text, "pkg/sub/mod.py"))
      assert.is_true(F.said():find("x.py", 1, true) ~= nil, F.said())
    end
  end)

  it("is not a module of that name in another package", function()
    for _, text in ipairs({
      "from .sub import mod\n",
      "from top import mod\n",
      "from . import a, module, mod2\n",
      "from . import *\n",
      "from .a import mod\n",
      "from . import a  # mod\n",
    }) do
      assert.equals(text, python(text, "pkg/new.py"))
    end
  end)

  it("is not what the package binds to that name itself", function()
    local text = "from . import mod\n"
    for _, init in ipairs({
      "from .mod import mod\n",
      "from .mod import (\n  a,  # one\n  thing as mod,\n)\n",
      "def mod():\n  pass\n",
      "class mod:\n  pass\n",
      "mod = 1\n",
      "import os as mod\n",
    }) do
      assert.equals(text, python(text, "pkg/new.py", nil, { ["pkg/__init__.py"] = init }))
    end
    for _, init in ipairs({ "from . import mod\n", "from .mod import model\nmodel = 1\n" }) do
      assert.equals(
        "from . import new as mod\n",
        python(text, "pkg/new.py", nil, { ["pkg/__init__.py"] = init })
      )
    end
  end)

  it("is not what a module beside a plain directory of that name holds", function()
    local files = { ["p/u.py"] = "", ["p/u/mod.py"] = "", ["p/x.py"] = "from .u import mod\n" }
    assert.equals("from .u import mod\n", after(files, "p/u/mod.py", "p/u/new.py", "p/x.py"))
    files["p/u.py"] = nil
    assert.equals("from .u import new as mod\n", after(files, "p/u/mod.py", "p/u/new.py", "p/x.py"))
  end)

  it("can be a directory", function()
    local files =
      { ["p/__init__.py"] = "", ["p/d/__init__.py"] = "", ["p/x.py"] = "from . import d, e\n" }
    assert.equals("from . import n as d, e\n", after(files, "p/d", "p/n", "p/x.py"))
    assert.equals("from . import e; from q import d\n", after(files, "p/d", "q/d", "p/x.py"))
    files["p/d/__init__.py"] = nil
    files["p/d/data.json"] = ""
    assert.equals("from . import d, e\n", after(files, "p/d", "p/n", "p/x.py"))
  end)

  it("follows in the buffer, and after the importing file has moved with it", function()
    local dir = F.project({ ["o/x.py"] = "from . import a\nfrom .. import o\n", ["o/a.py"] = "" })
    local buf = F.open(dir .. "/o/x.py")
    F.rename("o", "n")
    assert.equals("from . import a\nfrom .. import n as o", F.text(buf))
  end)
end)

describe("a python package below src/", function()
  after_each(F.done)

  ---@param text string
  ---@param old string
  ---@param new string
  ---@param more table<string, string>|nil
  ---@return string tests/x.py
  local function src(text, old, new, more)
    local files = {
      ["src/pkg/__init__.py"] = "",
      ["src/pkg/u.py"] = "",
      ["src/pkg/sub/__init__.py"] = "",
      ["tests/x.py"] = text,
    }
    return after(vim.tbl_extend("force", files, more or {}), old, new, "tests/x.py")
  end

  it("is followed by absolute imports", function()
    assert.equals(
      "from pkg.v import f\nimport os, pkg.v as u\nfrom pkg import v as u\n",
      src(
        "from pkg.u import f\nimport os, pkg.u as u\nfrom pkg import u\n",
        "src/pkg/u.py",
        "src/pkg/v.py"
      )
    )
    assert.equals(
      "from pkg.sub.u import f\n",
      src("from pkg.u import f\n", "src/pkg/u.py", "src/pkg/sub/u.py")
    )
    assert.equals(
      "import new\nfrom new.u import f\nfrom new import u\n",
      src("import pkg\nfrom pkg.u import f\nfrom pkg import u\n", "src/pkg", "src/new")
    )
  end)

  it("keeps names that start at the project", function()
    assert.equals("import src.pkg.v\n", src("import src.pkg.u\n", "src/pkg/u.py", "src/pkg/v.py"))
    local text = "from pkg.u import f\n"
    assert.equals(text, src(text, "src/pkg/u.py", "src/pkg/v.py", { ["pkg/u.py"] = "" }))
  end)

  it("gives a moved file the names below src/", function()
    local files = { ["src/a/x.py"] = "from .y import f\n", ["src/a/y.py"] = "" }
    assert.equals("from a.y import f\n", after(files, "src/a/x.py", "tests/x.py", "tests/x.py"))
  end)

  it("belongs to the project around src/", function()
    local files =
      { ["one/src/u.py"] = "", ["one/t.py"] = "import u\n", ["two/t.py"] = "import u\n" }
    local dir = F.project(files)
    F.rename("one/src/u.py", "one/src/v.py")
    assert.equals("import v\n", F.read(dir .. "/one/t.py"))
    assert.equals("import u\n", F.read(dir .. "/two/t.py"))
  end)

  it("can lie beside a pyproject.toml, too", function()
    assert.equals(
      "from pkg.v import f\n",
      after({
        ["one/pyproject.toml"] = "",
        ["one/pkg/u.py"] = "",
        ["one/t.py"] = "from pkg.u import f\n",
      }, "one/pkg/u.py", "one/pkg/v.py", "one/t.py")
    )
  end)
end)
