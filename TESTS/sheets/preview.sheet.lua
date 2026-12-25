-- Live check of the question before references change: neo-tree's events are fired by a double (as in the specs), the
-- preview, its keys and the buffers are real. A project in a temp folder. The whole way through the real neo-tree is in
-- neotree-rename-delete.sheet.lua, which needs that plugin.
return {
  id = "neotree-fs-refactor.preview",
  title = "neotree-fs-refactor: a rename shows what would change; Y changes it, every other way out does not",
  feature = "neotree-fs-refactor.preview",
  engine = "rpc",
  minit = "tests/minimal_init.lua",
  sizes = { { rows = 24, cols = 80 } },
  steps = {
    {
      lua = [[vim.opt.shortmess:append("I"); vim.o.ruler = false; vim.o.showcmd = false; vim.o.swapfile = false
      if vim.fn.exists("+messagesopt") == 1 then vim.o.messagesopt = "wait:0,history:500" end
      -- the events module of neo-tree: subscribe and fire, nothing else
      local handlers = {}
      package.preload["neo-tree"] = function() return {} end
      package.preload["neo-tree.sources.manager"] = function() return {} end
      package.preload["neo-tree.events"] = function()
        return {
          FILE_RENAMED = "file_renamed",
          FILE_MOVED = "file_moved",
          FILE_DELETED = "file_deleted",
          subscribe = function(h) handlers[#handlers + 1] = h end,
          unsubscribe = function() end,
        }
      end
      _G.fire = function(event, args)
        for _, h in ipairs(handlers) do
          if h.event == event then h.handler(args) end
        end
      end
      _G.F = dofile(vim.fn.getcwd() .. "/tests/fixture.lua")
      _G.root = _G.F.project({
        ["lua/app/old.lua"] = "return {}\n",
        ["lua/app/gone.lua"] = "return {}\n",
        ["lua/user.lua"] = 'local old = require("app.old")\nlocal gone = require("app.gone")\n',
        ["lua/other.lua"] = 'return require("app.old")\n',
      })
      _G.text = function(rel) return _G.F.read(_G.root .. "/" .. rel) end
      _G.has = function(rel, part) return (_G.text(rel) or ""):find(part, 1, true) ~= nil end
      _G.heard = function(part) return _G.F.said():find(part, 1, true) ~= nil end
      _G.asks = function(part)
        return vim.api.nvim_win_get_config(0).relative ~= ""
          -- paths are shown with the separator of the system
          and table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):gsub("\\", "/"):find(part, 1, true) ~= nil
      end
      -- a rename or a move on disk, then the event
      _G.move = function(event, from, to)
        from, to = _G.root .. "/lua/" .. from, _G.root .. "/lua/" .. to
        vim.fn.mkdir(vim.fs.dirname(to), "p")
        assert(vim.uv.fs_rename(from, to))
        _G.fire(event, { source = from, destination = to })
      end
      require("neotree-fs-refactor").setup({ debounce_ms = 10 })]],
      note = "a project of four files, two of them name app.old",
    },
    { lua = [[vim.cmd.edit(_G.root .. "/lua/user.lua")]], note = "one of them is open" },
    { keys = "ggO-- my unsaved line<Esc>", note = "with text that is not saved" },

    {
      lua = [[_G.move("file_renamed", "app/old.lua", "app/new.lua")]],
      note = "app/old.lua is renamed",
    },
    {
      wait = [[_G.asks('require("app.new")') and _G.asks("lua/other.lua") and _G.asks("open buffer")]],
      timeout = 5000,
      note = "the preview names both files and the lines",
    },
    {
      expect = [[_G.has("lua/other.lua", "app.old") and _G.has("lua/user.lua", "app.old")]],
      note = "nothing is changed before the answer",
    },
    { keys = "<CR>" },
    {
      wait = [[_G.heard("Cancelled: no reference")]],
      timeout = 5000,
      note = "<CR> cancels, and that is said",
    },
    {
      expect = [[_G.has("lua/other.lua", "app.old") and vim.api.nvim_buf_get_lines(0, 1, 2, false)[1]:find("app.old", 1, true) ~= nil]],
      note = "all references stay",
    },

    {
      lua = [[_G.move("file_renamed", "app/new.lua", "app/old.lua"); _G.move("file_moved", "app/old.lua", "app/sub/old.lua")]],
      note = "back, then moved into a folder",
    },
    {
      wait = [[_G.asks('require("app.sub.old")')]],
      timeout = 5000,
      note = "asked again, for the move",
    },
    { keys = "y" },
    {
      expect = [[_G.asks("app.sub.old") and _G.has("lua/other.lua", "app.old")]],
      note = "a small y is no answer",
    },
    { keys = "Y" },
    {
      wait = [[_G.has("lua/other.lua", 'require("app.sub.old")')]],
      timeout = 5000,
      note = "Y changes the file",
    },
    {
      expect = [[table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n") == '-- my unsaved line\nlocal old = require("app.sub.old")\nlocal gone = require("app.gone")']],
      note = "and the open buffer, whose unsaved line is still there",
    },
    {
      expect = [[vim.bo.modified and _G.has("lua/user.lua", "app.old")]],
      note = "that buffer is not saved for the user",
    },
    { keys = "u" },
    {
      expect = [[vim.api.nvim_buf_get_lines(0, 1, 2, false)[1] == 'local old = require("app.old")']],
      note = "one undo takes it back",
    },

    {
      lua = [[os.remove(_G.root .. "/lua/app/gone.lua"); _G.fire("file_deleted", _G.root .. "/lua/app/gone.lua")]],
      note = "a file is deleted",
    },
    { wait = [[_G.heard("gone.lua")]], timeout = 5000, note = "the references to it are reported" },
    {
      expect = [[_G.has("lua/user.lua", "app.gone") and vim.api.nvim_win_get_config(0).relative == ""]],
      note = "and left alone, without a question",
    },
    { expect = [[vim.v.errmsg == ""]], note = "no error" },
    {
      lua = [[vim.cmd("enew!"); vim.fn.chdir(vim.fs.dirname(_G.root))]],
      note = "out of the project",
    },
  },
}
