---@diagnostic disable: undefined-global
-- TESTS/setup_spec.lua -- the plugin loads and setup() subscribes to neo-tree (a double: neo-tree is not needed).

local EVENTS =
  { FILE_RENAMED = "file_renamed", FILE_MOVED = "file_moved", FILE_DELETED = "file_deleted" }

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
end)
