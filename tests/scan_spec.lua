---@diagnostic disable: undefined-global
-- tests/scan_spec.lua -- which files on disk the plugin looks at and changes.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")

local REF = 'local b = require("a.b")\n'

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
end)
