---@diagnostic disable: undefined-global
-- TESTS/ts_resolve_spec.lua -- an import is only rewritten when it means the renamed file.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

local REF = 'import a from "./foo"\n'

---@param old string
---@param new string
---@param files table<string, string>
---@return string x.ts after the rename
local function after(old, new, files)
  local dir = F.project(vim.tbl_extend("force", { ["x.ts"] = REF, [old] = "" }, files))
  F.rename(old, new)
  return F.read(dir .. "/x.ts")
end

describe("an import that another file answers", function()
  after_each(F.done)

  it("stays when a file beside the renamed directory index has the name", function()
    assert.equals(REF, after("foo/index.ts", "bar/index.ts", { ["foo.ts"] = "" }))
    assert.equals(REF, after("foo/index.tsx", "foo/main.tsx", { ["foo.js"] = "" }))
  end)

  it("stays when the renamed file came second in the resolution order", function()
    assert.equals(REF, after("foo.js", "old.js", { ["foo.ts"] = "" }))
    assert.equals(REF, after("foo.tsx", "bar.tsx", { ["foo.ts"] = "" }))
    assert.equals(REF, after("foo/index.js", "foo/old.js", { ["foo/index.ts"] = "" }))
  end)

  it("still follows the file it meant", function()
    local new = 'import a from "./bar"\n'
    assert.equals(new, after("foo.ts", "bar.ts", { ["foo.js"] = "", ["foo/index.ts"] = "" }))
    assert.equals(new, after("foo/index.ts", "bar/index.ts", {}))
  end)
end)
