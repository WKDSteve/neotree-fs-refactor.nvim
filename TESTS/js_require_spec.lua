---@diagnostic disable: undefined-global
-- TESTS/js_require_spec.lua -- require() and import() of JavaScript/TypeScript follow a rename.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---@param before string
---@return string x.js after "u.js" became "v.js"
local function after(before)
  local dir = F.project({ ["x.js"] = before, ["u.js"] = "" })
  F.rename("u.js", "v.js")
  return F.read(dir .. "/x.js")
end

describe("require() and import() of a script", function()
  after_each(F.done)

  it("are rewritten", function()
    assert.equals('const a = require("./v")\n', after('const a = require("./u")\n'))
    assert.equals("require ( './v' ).run()\n", after("require ( './u' ).run()\n"))
    assert.equals('await import("./v")\n', after('await import("./u")\n'))
    assert.equals('import("./v", opts)\n', after('import("./u", opts)\n'))
  end)

  it("stay when they are not the whole name of the module", function()
    for _, line in ipairs({
      'require("./u" + suffix)\n',
      'myrequire("./u")\n',
      '$require("./u")\n',
      'require("./uu")\n',
    }) do
      assert.equals(line, after(line))
    end
  end)
end)
