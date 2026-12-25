-- Live check with the real neo-tree: a file of the tree is renamed with `r` and one deleted with `d`, both typed, in a
-- project in a temp folder. neo-tree's own delete is used, on throwaway files only (it has no trash).
-- neo-tree.nvim, nui.nvim and plenary.nvim come from $NEO_TREE_DIR (and its siblings), .deps/, a sibling checkout or the
-- user's lazy folder; without them the sheet is a reported skip.
local FIND = [[(function()
  local cwd = vim.fn.getcwd()
  for _, d in ipairs({
    vim.env.NEO_TREE_DIR and vim.fs.dirname(vim.env.NEO_TREE_DIR) or "",
    cwd .. "/.deps",
    vim.fs.dirname(cwd),
    vim.env.LOCALAPPDATA and (vim.env.LOCALAPPDATA .. "/nvim-data/lazy") or "",
    vim.env.HOME and (vim.env.HOME .. "/.local/share/nvim/lazy") or "",
  }) do
    if d ~= "" and vim.fn.isdirectory(d .. "/neo-tree.nvim/lua/neo-tree") == 1
      and vim.fn.isdirectory(d .. "/nui.nvim/lua/nui") == 1
      and vim.fn.isdirectory(d .. "/plenary.nvim/lua/plenary") == 1 then return d end
  end
end)()]]

return {
  id = "neotree-fs-refactor.rename-delete",
  title = "neotree-fs-refactor: r and d in the real neo-tree lead to the preview and to the report",
  feature = "neotree-fs-refactor.rename-delete",
  engine = "rpc",
  minit = "tests/minimal_init.lua",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = FIND .. " ~= nil",
      reason = "neo-tree.nvim, nui.nvim or plenary.nvim is not installed here",
    },
  },
  steps = {
    {
      lua = [[vim.opt.shortmess:append("I"); vim.o.ruler = false; vim.o.showcmd = false; vim.o.swapfile = false
      if vim.fn.exists("+messagesopt") == 1 then vim.o.messagesopt = "wait:0,history:500" end
      local deps = ]]
        .. FIND
        .. [[

      for _, name in ipairs({ "neo-tree.nvim", "nui.nvim", "plenary.nvim" }) do
        vim.opt.rtp:append(deps .. "/" .. name)
      end
      vim.cmd("runtime plugin/neo-tree.lua")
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
          and table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find(part, 1, true) ~= nil
      end
      require("neo-tree").setup({
        enable_git_status = false,
        enable_diagnostics = false,
        log_level = "error",
        default_component_configs = { icon = { enabled = false } },
        filesystem = { use_libuv_file_watcher = false },
      })
      require("neotree-fs-refactor").setup({ debounce_ms = 10 })
      -- the tree is there and its cursor on the line of `name`
      _G.on = function(name)
        if vim.bo.filetype ~= "neo-tree" then return false end
        for i, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
          if l:find(name, 1, true) then
            vim.api.nvim_win_set_cursor(0, { i, 0 })
            return true
          end
        end
        return false
      end]],
      note = "a project of four files, two of them name app.old; neo-tree and the plugin set up",
    },
    {
      lua = [[vim.cmd("Neotree reveal_file=" .. vim.fn.fnameescape(_G.root .. "/lua/app/old.lua"))]],
      note = "the tree, on the file",
    },
    { wait = [[_G.on("old.lua")]], timeout = 15000 },
    { keys = "r" },
    {
      wait = [[vim.api.nvim_get_mode().mode == "i" and vim.api.nvim_get_current_line():find("old.lua", 1, true) ~= nil]],
      timeout = 5000,
      note = "neo-tree asks for the name",
    },
    { input = "<End><C-u>new.lua<CR>" },
    {
      wait = [[_G.asks('require("app.new")')]],
      timeout = 5000,
      note = "the preview comes up by itself",
    },
    {
      expect = [[_G.has("lua/other.lua", "app.old") and _G.text("lua/app/new.lua") ~= nil]],
      note = "renamed, no reference changed yet",
    },
    { keys = "Y" },
    {
      wait = [[_G.has("lua/other.lua", "app.new") and _G.has("lua/user.lua", "app.new")]],
      timeout = 5000,
      note = "Y changes both files",
    },

    { wait = [[_G.on("gone.lua")]], timeout = 5000 },
    { keys = "d" },
    { wait = [[vim.bo.filetype ~= "neo-tree"]], timeout = 5000, note = "neo-tree asks" },
    { input = "<C-u>y<CR>" },
    {
      wait = [[_G.text("lua/app/gone.lua") == nil and _G.heard("gone.lua")]],
      timeout = 5000,
      note = "deleted, and the file that still names it is reported",
    },
    {
      expect = [[_G.has("lua/user.lua", "app.gone") and vim.v.errmsg == ""]],
      note = "its line is left alone; no error",
    },
    {
      lua = [[vim.cmd("Neotree close"); vim.fn.chdir(vim.fs.dirname(_G.root))]],
      note = "out of the project",
    },
  },
}
