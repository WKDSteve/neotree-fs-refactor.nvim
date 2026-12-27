---@diagnostic disable: undefined-global
-- TESTS/notify_spec.lua -- which notifications the plugin sends, and where.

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

  it("says nothing about a rename without references when notify_on_refactor is false", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/lua", "p")
    vim.fn.writefile({ "return {}" }, dir .. "/lua/new.lua")
    local config = vim.tbl_extend("force", require("neotree-fs-refactor.config.DEFAULTS"), {
      notify_on_refactor = false,
    })
    local got = {}
    vim.notify = function(msg)
      got[#got + 1] = msg
    end
    local refactor = require("neotree-fs-refactor.core.refactor")
    refactor.rename_references(dir .. "/lua/old.lua", dir .. "/lua/new.lua", config, dir)
    local quiet = #got
    config.notify_on_refactor = true
    refactor.rename_references(dir .. "/lua/old.lua", dir .. "/lua/new.lua", config, dir)
    vim.fn.delete(dir, "rf")
    assert.equals(0, quiet)
    assert.equals(2, #got)
  end)
end)
