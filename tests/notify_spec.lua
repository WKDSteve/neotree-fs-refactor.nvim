---@diagnostic disable: undefined-global
-- tests/notify_spec.lua -- which notifications the plugin sends, and where.

describe("notify", function()
  local real = vim.notify

  after_each(function()
    vim.notify = real
  end)

  it("uses the vim.notify of now, not the one of the plugin's start", function()
    local notify = require("neotree-fs-refactor.utils.notify")
    local got = {}
    vim.notify = function(msg, level)
      got[#got + 1] = { msg, level }
    end
    notify.warn("hello")
    assert.equals(1, #got)
    assert.equals("[neotree-fs-refactor] hello", got[1][1])
    assert.equals(vim.log.levels.WARN, got[1][2])
  end)
end)
