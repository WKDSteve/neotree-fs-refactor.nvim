-- TESTS/sheets_spec.lua -- the live checks of TESTS/sheets/*.sheet.lua (testing.sheet), run by the
-- RPC klicker in a child editor. Busted style on purpose: each sheet is its own case named
-- `sheet:<id>`, the name `testing sheets report` finds the result by.
-- @cache-inputs TESTS/sheets/ TESTS/fixture.lua TESTS/neotree.lua
---@diagnostic disable: undefined-global
-- luacheck: read globals describe it pending

local ok, sheet = pcall(require, "testing.sheet")
if not ok then
  -- TESTS/run_tests.sh runs the specs on plenary.nvim alone; scripts/test.sh has testing.nvim and fails without it.
  describe("test sheets", function()
    pending("need testing.nvim (scripts/test.sh)", function() end)
  end)
  return
end
local this = vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p"))
local root = vim.fs.dirname(vim.fs.dirname(this))

describe("test sheets", function()
  for _, path in ipairs(sheet.files(root .. "/TESTS/sheets")) do
    local s, err = sheet.load(path)
    it(s and sheet.spec_name(s) or path, function()
      assert(s, err)
      sheet.check(s, { root = root })
    end)
  end
end)
