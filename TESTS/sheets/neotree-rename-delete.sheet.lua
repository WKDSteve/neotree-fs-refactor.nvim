-- Live check with the real neo-tree: a file of the tree is renamed with `r` and one deleted with `d`, both typed, in a
-- project in a temp folder. neo-tree's own delete is used, on throwaway files only (it has no trash).
-- Where neo-tree.nvim, nui.nvim and plenary.nvim come from: TESTS/neotree.lua; without them the sheet is a reported skip.
return {
  id = "neotree-fs-refactor.rename-delete",
  title = "neotree-fs-refactor: r and d in the real neo-tree lead to the preview and to the report",
  feature = "neotree-fs-refactor.rename-delete",
  engine = "rpc",
  minit = "TESTS/minimal_init.lua",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/neotree.lua").find() ~= nil]],
      reason = "neo-tree.nvim, nui.nvim or plenary.nvim is not installed here",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/neotree.lua").setup({
        ["lua/app/old.lua"] = "return {}\n",
        ["lua/app/gone.lua"] = "return {}\n",
        ["lua/user.lua"] = 'local old = require("app.old")\nlocal gone = require("app.gone")\n',
        ["lua/other.lua"] = 'return require("app.old")\n',
      })]],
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
