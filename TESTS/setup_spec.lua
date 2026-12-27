---@diagnostic disable: undefined-global
-- TESTS/setup_spec.lua -- the plugin loads and setup() subscribes to neo-tree (a double: neo-tree is not needed).

local EVENTS = { FILE_RENAMED = "file_renamed", FILE_MOVED = "file_moved", FILE_DELETED = "file_deleted" }

describe("setup", function()
  local subscribed

  before_each(function()
    subscribed = {}
    package.loaded["neo-tree"] = {}
    package.loaded["neo-tree.sources.manager"] = {}
    package.loaded["neo-tree.events"] = vim.tbl_extend("error", {
      subscribe = function(handler)
        subscribed[#subscribed + 1] = handler
      end,
      unsubscribe = function(handler)
        subscribed = vim.tbl_filter(function(h)
          return (h.id or h) ~= (handler.id or handler)
        end, subscribed)
      end,
    }, EVENTS)
  end)

  after_each(function()
    package.loaded["neo-tree"] = nil
    package.loaded["neo-tree.sources.manager"] = nil
    package.loaded["neo-tree.events"] = nil
  end)

  it("loads and subscribes to the three file events", function()
    local plugin = require("neotree-fs-refactor")
    plugin.setup({ debounce_ms = 0 })

    assert.is_true(plugin.config.enabled)
    local events = vim.tbl_map(function(h)
      return h.event
    end, subscribed)
    table.sort(events)
    assert.equals("file_deleted file_moved file_renamed", table.concat(events, " "))
  end)

  it("listens once after a second setup(), and not at all once disabled", function()
    local plugin = require("neotree-fs-refactor")
    plugin.setup({ debounce_ms = 0 })
    plugin.setup({ debounce_ms = 0 })
    assert.equals(3, #subscribed)
    plugin.setup({ enabled = false })
    assert.equals(0, #subscribed)
  end)

  it("does not refactor on a direct call once disabled", function()
    local plugin = require("neotree-fs-refactor")
    local request = require("neotree-fs-refactor.core.request")
    local real_rename, real_notify = request.rename, vim.notify
    local renames, warnings = 0, {}
    request.rename = function()
      renames = renames + 1
    end
    vim.notify = function(msg, level)
      if level == vim.log.levels.WARN then
        warnings[#warnings + 1] = msg
      end
    end
    local ok, err = pcall(function()
      plugin.setup({ enabled = false })
      plugin.refactor("/a/lua/x.lua", "/a/lua/y.lua")
    end)
    request.rename, vim.notify = real_rename, real_notify
    assert.is_true(ok, tostring(err))
    assert.equals(0, renames)
    assert.equals(1, #warnings)
    assert.is_truthy(warnings[1]:find("disabled", 1, true))
  end)

  it("hands log_level to the logger", function()
    local plugin = require("neotree-fs-refactor")
    local logger = require("neotree-fs-refactor.utils.logger")
    plugin.setup({ log_level = "debug" })
    assert.equals("debug", logger.current_level)
    plugin.setup({})
    assert.equals("info", logger.current_level)
  end)
end)
