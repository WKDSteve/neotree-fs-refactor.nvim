---@diagnostic disable: undefined-global
-- TESTS/preview_spec.lua -- nothing changes before the user has seen it and said yes.

local F = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/fixture.lua")
local uv = vim.uv or vim.loop
local ROOT = vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h"))

local REF = 'require("a.b")\n'
local NEW = 'require("a.c")\n'

local request = require("neotree-fs-refactor.core.request")
local list_uis = vim.api.nvim_list_uis

---@return integer|nil win
local function preview()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= "" then
      return win
    end
  end
end

---@return string
local function shown()
  local win = preview()
  return win and F.text(vim.api.nvim_win_get_buf(win)) or ""
end

---@param text string
---@return boolean
local function said(text)
  return F.said():find(text, 1, true) ~= nil
end

---@param cond fun(): boolean
local function wait_for(cond)
  assert.is_true(vim.wait(5000, cond, 5), "timed out; said: " .. F.said())
end

---@param keys string
local function press(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
end

---Rename on disk and hand it to the plugin, as the event does.
---@param old string
---@param new string
---@param opts table|nil
local function rename(old, new, opts)
  local cwd = vim.fn.getcwd()
  assert(uv.fs_rename(cwd .. "/" .. old, cwd .. "/" .. new))
  request.rename("rename", cwd .. "/" .. old, cwd .. "/" .. new, require("neotree-fs-refactor.config").setup(opts))
end

describe("preview", function()
  before_each(function()
    vim.api.nvim_list_uis = function()
      return { {} }
    end
  end)

  after_each(function()
    request.cancel_all()
    vim.wait(20)
    vim.api.nvim_list_uis = list_uis
    F.done()
  end)

  it("shows files, lines and numbers, and changes them on Y", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = "local x\n" .. REF, ["y.lua"] = REF .. REF })
    rename("lua/a/b.lua", "lua/a/c.lua")
    local text = shown()
    for _, part in ipairs({ "2 file(s), 3 line(s)", "x.lua", "y.lua", '2 - require("a.b")', '+ require("a.c")' }) do
      assert.is_true(text:find(part, 1, true) ~= nil, part .. " not in " .. text)
    end
    assert.equals("local x\n" .. REF, F.read(dir .. "/x.lua"))
    press("Y")
    wait_for(function()
      return said("Files changed: 2")
    end)
    assert.equals("local x\n" .. NEW, F.read(dir .. "/x.lua"))
    assert.equals(NEW .. NEW, F.read(dir .. "/y.lua"))
  end)

  it("changes nothing on any other way out, and says so", function()
    for _, keys in ipairs({ "<CR>", "<Esc>", "q", "n", ":q<CR>", ":enew<CR>" }) do
      local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF, ["y.lua"] = REF })
      local buf = F.open(dir .. "/y.lua")
      rename("lua/a/b.lua", "lua/a/c.lua")
      assert.is_true(preview() ~= nil, keys)
      press(keys)
      wait_for(function()
        return said("Cancelled")
      end)
      assert.is_true(said("2 file(s), 2 line(s)"), F.said())
      assert.equals(REF, F.read(dir .. "/x.lua"), keys)
      assert.equals('require("a.b")', F.text(buf), keys)
      if preview() then -- :enew put another buffer into the float
        vim.api.nvim_win_close(assert(preview()), true)
      end
      F.done()
    end
  end)

  it("refuses without a UI, unless confirm = false", function()
    vim.api.nvim_list_uis = list_uis
    if #list_uis() > 0 then
      print("n/a  this run has a UI")
      return
    end
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    rename("lua/a/b.lua", "lua/a/c.lua")
    assert.is_nil(preview())
    assert.is_true(said("no UI"), F.said())
    assert.equals(REF, F.read(dir .. "/x.lua"))
    assert(uv.fs_rename(dir .. "/lua/a/c.lua", dir .. "/lua/a/b.lua"))
    rename("lua/a/b.lua", "lua/a/c.lua", { confirm = false })
    assert.equals(NEW, F.read(dir .. "/x.lua"))
  end)

  it("does not open when no file refers to the path", function()
    F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = "-- a.b\n" })
    rename("lua/a/b.lua", "lua/a/c.lua")
    assert.is_nil(preview())
    assert.is_true(said("No references found"), F.said())
  end)

  it("keeps what was written between the preview and the yes", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["moved.lua"] = REF, ["added.lua"] = REF, ["gone.lua"] = REF })
    rename("lua/a/b.lua", "lua/a/c.lua")
    F.write(dir .. "/moved.lua", "-- new first line\n" .. REF)
    F.write(dir .. "/added.lua", REF .. "-- new last line\n")
    assert(uv.fs_unlink(dir .. "/gone.lua"))
    press("Y")
    wait_for(function()
      return said("Files changed: 1")
    end)
    assert.equals("-- new first line\n" .. REF, F.read(dir .. "/moved.lua"))
    assert.equals(NEW .. "-- new last line\n", F.read(dir .. "/added.lua"))
    assert.is_nil(F.read(dir .. "/gone.lua"))
    assert.is_true(said("Not updated: moved.lua"), F.said())
    assert.is_true(said("Not updated: gone.lua"), F.said())
  end)

  it("keeps unsaved text in a buffer opened or edited after the preview", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = "local x\r\n" .. REF, ["y.lua"] = REF, ["z.lua"] = REF })
    local y = F.open(dir .. "/y.lua")
    rename("lua/a/b.lua", "lua/a/c.lua")
    local x, z = F.open(dir .. "/x.lua"), F.open(dir .. "/z.lua")
    vim.api.nvim_buf_set_lines(x, 0, 1, false, { "local mine" })
    vim.api.nvim_buf_set_lines(y, 0, 0, false, { "-- mine" })
    vim.api.nvim_buf_set_lines(z, 0, 0, false, { "-- mine" })
    vim.bo[z].modifiable = false
    press("Y")
    wait_for(function()
      return said("Buffers updated: 1")
    end)
    assert.is_true(F.text(x):find('^local mine\r?\nrequire%("a.c"%)$') ~= nil, F.text(x))
    assert.equals('-- mine\nrequire("a.b")', F.text(y))
    assert.equals("local x\r\n" .. REF, F.read(dir .. "/x.lua"))
    assert.equals(REF, F.read(dir .. "/z.lua"))
    assert.is_true(said("Not updated: y.lua"), F.said())
    assert.is_true(said("Not updated: z.lua (it has unsaved changes)"), F.said())
  end)

  it("saves with auto_save only what holds nothing else", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF, ["y.lua"] = REF, ["z.lua"] = REF })
    F.open(dir .. "/x.lua")
    local y = F.open(dir .. "/y.lua")
    F.open(dir .. "/z.lua")
    vim.api.nvim_buf_set_lines(y, 1, 1, false, { "-- mine" })
    rename("lua/a/b.lua", "lua/a/c.lua", { auto_save = true })
    F.write(dir .. "/z.lua", REF .. "-- another program\n")
    press("Y")
    wait_for(function()
      return said("Buffers updated: 3")
    end)
    assert.equals(NEW, F.read(dir .. "/x.lua"))
    assert.equals(REF, F.read(dir .. "/y.lua"))
    assert.equals(REF .. "-- another program\n", F.read(dir .. "/z.lua"))
    assert.is_true(said("Not saved: y.lua"), F.said())
    assert.is_true(said("Not saved: z.lua"), F.said())
  end)

  it("handles renames one after the other", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    rename("lua/a/b.lua", "lua/a/c.lua")
    rename("lua/a/c.lua", "lua/a/d.lua")
    vim.fn.chdir(dir .. "/lua") -- the project stays the one of the rename
    assert.is_true(shown():find('+ require("a.c")', 1, true) ~= nil, shown())
    press("Y")
    wait_for(function()
      return shown():find('+ require("a.d")', 1, true) ~= nil
    end)
    assert.equals(NEW, F.read(dir .. "/x.lua"))
    press("Y")
    wait_for(function()
      return F.read(dir .. "/x.lua") == 'require("a.d")\n'
    end)
  end)

  it("handles two quick events for the same old path in their order", function()
    local handlers = {}
    package.loaded["neo-tree.sources.manager"] = {}
    package.loaded["neo-tree.events"] = {
      FILE_RENAMED = "file_renamed",
      FILE_MOVED = "file_moved",
      FILE_DELETED = "file_deleted",
      subscribe = function(h)
        handlers[h.event] = h.handler
      end,
      unsubscribe = function() end,
    }
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local events = require("neotree-fs-refactor.core.event_handlers")
    events.setup(require("neotree-fs-refactor.config").setup({ debounce_ms = 1 }))
    local b, c = dir .. "/lua/a/b.lua", dir .. "/lua/a/c.lua"
    assert(uv.fs_rename(b, c))
    handlers.file_renamed({ source = b, destination = c })
    F.write(b, "") -- a new file under the old name, renamed at once
    assert(uv.fs_rename(b, dir .. "/lua/a/e.lua"))
    handlers.file_renamed({ source = b, destination = dir .. "/lua/a/e.lua" })
    wait_for(function()
      return shown():find('+ require("a.c")', 1, true) ~= nil
    end)
    events.cleanup()
    events.unsubscribe()
    wait_for(function()
      return said("Cancelled")
    end)
    assert.is_nil(preview())
    package.loaded["neo-tree.sources.manager"] = nil
    package.loaded["neo-tree.events"] = nil
  end)

  it("waits until an input that has the focus is answered", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].buftype = "prompt"
    local input = vim.api.nvim_open_win(buf, true, { relative = "editor", row = 1, col = 1, width = 20, height = 1 })
    rename("lua/a/b.lua", "lua/a/c.lua")
    vim.wait(50)
    assert.equals(input, vim.api.nvim_get_current_win())
    assert.equals(input, preview())

    vim.api.nvim_win_close(input, true)
    wait_for(function()
      return shown():find('+ require("a.c")', 1, true) ~= nil
    end)
    press("Y")
    wait_for(function()
      return F.read(dir .. "/x.lua") == NEW
    end)
  end)

  it("drops what waits for an input when everything is cancelled", function()
    F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].buftype = "prompt"
    local input = vim.api.nvim_open_win(buf, true, { relative = "editor", row = 1, col = 1, width = 20, height = 1 })
    rename("lua/a/b.lua", "lua/a/c.lua")
    request.cancel_all()
    vim.api.nvim_win_close(input, true)
    vim.wait(50)
    assert.is_nil(preview())
  end)

  it("shows the part that changes of a very long line", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = ("ä"):rep(5000) .. ' require("a.b") ' .. ("ö"):rep(5000) })
    rename("lua/a/b.lua", "lua/a/c.lua")
    assert.is_true(shown():find('require("a.c")', 1, true) ~= nil, shown())
    assert.is_true(#shown() < 1500)
    press("Y")
    wait_for(function()
      return F.read(dir .. "/x.lua"):find('require("a.c")', 1, true) ~= nil
    end)
  end)

  it("answers to real keys in an editor with a UI @spawn", function()
    local dir = F.project({ ["lua/a/b.lua"] = "", ["x.lua"] = REF })
    local xdg = F.dir({})
    -- Never the user's configuration: -u NONE, and directories of its own
    local job = vim.fn.jobstart({ vim.v.progpath, "--embed", "-n", "-i", "NONE", "-u", "NONE", "--noplugin" }, {
      rpc = true,
      cwd = dir,
      env = { XDG_CONFIG_HOME = xdg, XDG_DATA_HOME = xdg, XDG_STATE_HOME = xdg, XDG_CACHE_HOME = xdg },
    })
    assert.is_true(job > 0)
    local ok, err = pcall(function()
      vim.rpcrequest(job, "nvim_ui_attach", 80, 24, {})
      vim.rpcrequest(
        job,
        "nvim_exec_lua",
        [[local root, dir = ...
        vim.opt.rtp:prepend(root)
        vim.notify = function() end
        assert(vim.uv.fs_rename(dir .. "/lua/a/b.lua", dir .. "/lua/a/c.lua"))
        require("neotree-fs-refactor").refactor(dir .. "/lua/a/b.lua", dir .. "/lua/a/c.lua")]],
        { ROOT, dir }
      )
      assert.equals(2, #vim.rpcrequest(job, "nvim_list_wins"))
      assert.equals(REF, F.read(dir .. "/x.lua"))
      vim.rpcrequest(job, "nvim_input", "Y")
      wait_for(function()
        return F.read(dir .. "/x.lua") == NEW
      end)
      assert.equals(1, #vim.rpcrequest(job, "nvim_list_wins"))
    end)
    vim.fn.jobstop(job)
    assert.is_true(ok, tostring(err))
  end)
end)
