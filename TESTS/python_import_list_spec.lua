---@diagnostic disable: undefined-global
-- TESTS/python_import_list_spec.lua -- "import a, b": every name of the list follows a rename.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---@param before string
---@return string x.py after "utils.py" became "helpers.py"
local function after(before)
  local dir = F.project({ ["x.py"] = before, ["utils.py"] = "" })
  F.rename("utils.py", "helpers.py")
  return F.read(dir .. "/x.py")
end

describe("a python import list", function()
  after_each(F.done)

  it("follows the rename behind a comma", function()
    assert.equals("import os, helpers\n", after("import os, utils\n"))
    assert.equals(
      "  import os as o, helpers as u, sys\n",
      after("  import os as o, utils as u, sys\n")
    )
    assert.equals("import helpers, helpers  # utils\r\n", after("import utils, utils  # utils\r\n"))
  end)

  it("leaves other commas alone", function()
    for _, line in ipairs({
      "from os import path, utils\n",
      "import os  # then, utils\n",
      "import os, utils.sub\n",
      "import os, myutils\n",
      "print(import_, utils)\n",
      "import os; print(os, utils)\n",
    }) do
      assert.equals(line, after(line))
    end
  end)
end)
