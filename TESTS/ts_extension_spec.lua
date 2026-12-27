---@diagnostic disable: undefined-global
-- TESTS/ts_extension_spec.lua -- imports that write out the extension or "/index".

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

---@param spec string specifier in x.ts before the rename
---@param old string
---@param new string
---@param files table<string, string>|nil
---@return string specifier after it
local function after(spec, old, new, files)
  local all = vim.tbl_extend(
    "force",
    { ["x.ts"] = ('import a from "%s"\n'):format(spec), [old] = "" },
    files or {}
  )
  local dir = F.project(all)
  F.rename(old, new)
  return (F.read(dir .. "/x.ts"):match('"(.*)"'))
end

describe("an import with the file written out", function()
  after_each(F.done)

  it("keeps the way it is written", function()
    assert.equals("./v.ts", after("./u.ts", "u.ts", "v.ts"))
    assert.equals("./v.js", after("./u.js", "u.ts", "v.ts"))
    assert.equals("./v.js", after("./u.js", "u.tsx", "v.tsx"))
    assert.equals("./v.jsx", after("./u.jsx", "u.tsx", "v.tsx"))
    assert.equals("./lib/v.js", after("./u.js", "u.js", "lib/v.js"))
    assert.equals("./knob/index", after("./ui/index", "ui/index.ts", "knob/index.ts"))
    assert.equals("./knob/index.js", after("./ui/index.js", "ui/index.ts", "knob/index.ts"))
    assert.equals("./knob", after("./ui/index", "ui/index.ts", "knob.ts"))
  end)

  it("stays when it names another file", function()
    assert.equals("./u.js", after("./u.js", "u.ts", "v.ts", { ["u.js"] = "" }))
    assert.equals("./u.ts", after("./u.ts", "u.js", "v.js"))
    assert.equals("./u.css", after("./u.css", "u.ts", "v.ts"))
  end)

  it("stays when TypeScript reads the written .js as the .ts beside it", function()
    assert.equals("./u.js", after("./u.js", "u.js", "v.js", { ["u.ts"] = "" }))
    assert.equals("./u.jsx", after("./u.jsx", "u.jsx", "v.jsx", { ["u.tsx"] = "" }))

    -- a JavaScript file means the file itself
    local dir = F.project({ ["x.js"] = 'import a from "./u.js"\n', ["u.js"] = "", ["u.ts"] = "" })
    F.rename("u.js", "v.js")
    assert.equals('import a from "./v.js"\n', F.read(dir .. "/x.js"))
  end)
end)
