---@diagnostic disable: undefined-global
-- TESTS/import_refs_spec.lua -- Python and TypeScript/JavaScript references.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---`ref` with `before`, after renaming `old` to `new`.
---@param ref string
---@param before string
---@param old string
---@param new string
---@param files table<string, string>|nil further files
---@return string after
local function after(ref, before, old, new, files)
  local dir = F.project(vim.tbl_extend("force", { [ref] = before, [old] = "" }, files or {}))
  F.rename(old, new)
  return F.read(dir .. "/" .. ref)
end

describe("python references", function()
  after_each(F.done)

  it("leave a name alone that is imported from another module", function()
    assert.equals(
      "from foo import utils\nimport helpers\n",
      after("x.py", "from foo import utils\nimport utils\n", "utils.py", "helpers.py")
    )
  end)

  it("stay, with a warning, when no import can name the new path", function()
    local outside = F.dir({}) .. "/u.py"
    for _, new in ipairs({ outside, "pkg/my-u.py", "pkg/u.v2.py", "pkg/2u.py" }) do
      assert.equals(
        "from pkg.u import a\n",
        after("x.py", "from pkg.u import a\n", "pkg/u.py", new)
      )
      assert.is_true(F.said():find("1 file(s) still reference pkg/u.py", 1, true) ~= nil, F.said())
    end
  end)

  it("are not mixed up with a project whose path only starts the same", function()
    local dir = F.project({ ["pkg/u.py"] = "", ["x.py"] = "from pkg.u import a\n" })
    F.rename("pkg/u.py", dir .. "2/pkg/u.py")
    assert.equals("from pkg.u import a\n", F.read(dir .. "/x.py"))
  end)

  it("keep the spacing and what follows", function()
    assert.equals(
      "from  pkg.v  import  a\nimport pkg.v as u, os\nimport pkg.uu\n",
      after(
        "x.py",
        "from  pkg.u  import  a\nimport pkg.u as u, os\nimport pkg.uu\n",
        "pkg/u.py",
        "pkg/v.py"
      )
    )
  end)
end)

describe("typescript references", function()
  after_each(F.done)

  it("take the new name literally", function()
    assert.equals(
      'import a from "./u%d"\n',
      after("x.ts", 'import a from "./u"\n', "u.ts", "u%d.ts")
    )
    assert.equals(
      "import './[id]-$x'\n",
      after("x.ts", "import './[a].b'\n", "[a].b.ts", "[id]-$x.ts")
    )
  end)

  it("leave a longer path alone", function()
    local text =
      'import a from "./util/x"\nimport b from "./utils"\nimport c from "../util"\nimport d from "util"\n'
    assert.equals(text, after("x.ts", text, "util.ts", "tool.ts"))
  end)
end)
