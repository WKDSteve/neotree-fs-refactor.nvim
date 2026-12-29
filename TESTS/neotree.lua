-- TESTS/neotree.lua -- the real neo-tree on a throwaway project, for the sheets. Loaded with dofile() in the child
-- editor, whose working directory is the repository (it is no spec of its own).

local M = {}

---The directory that holds neo-tree.nvim, nui.nvim and plenary.nvim: the one of $NEO_TREE_DIR, .deps/, the sibling
---checkouts or the user's lazy folder.
---@return string|nil dir
function M.find()
  local cwd = vim.fn.getcwd()
  for _, d in ipairs({
    vim.env.NEO_TREE_DIR and vim.fs.dirname(vim.env.NEO_TREE_DIR) or "",
    cwd .. "/.deps",
    vim.fs.dirname(cwd),
    vim.env.LOCALAPPDATA and (vim.env.LOCALAPPDATA .. "/nvim-data/lazy") or "",
    vim.env.HOME and (vim.env.HOME .. "/.local/share/nvim/lazy") or "",
  }) do
    if
      d ~= ""
      and vim.fn.isdirectory(d .. "/neo-tree.nvim/lua/neo-tree") == 1
      and vim.fn.isdirectory(d .. "/nui.nvim/lua/nui") == 1
      and vim.fn.isdirectory(d .. "/plenary.nvim/lua/plenary") == 1
    then
      return d
    end
  end
end

---A project with `files` as the working directory, neo-tree and the plugin set up, and the globals the steps use.
---@param files table<string, string> relative path -> bytes
function M.setup(files)
  vim.opt.shortmess:append("I")
  vim.o.ruler = false
  vim.o.showcmd = false
  vim.o.swapfile = false
  if vim.fn.exists("+messagesopt") == 1 then
    vim.o.messagesopt = "wait:0,history:500"
  end
  local deps = assert(M.find())
  for _, name in ipairs({ "neo-tree.nvim", "nui.nvim", "plenary.nvim" }) do
    vim.opt.rtp:append(deps .. "/" .. name)
  end
  vim.cmd("runtime plugin/neo-tree.lua")

  local F = dofile(vim.fn.getcwd() .. "/TESTS/fixture.lua")
  local root = F.project(files)
  _G.F, _G.root = F, root
  _G.text = function(rel)
    return F.read(root .. "/" .. rel)
  end
  _G.has = function(rel, part)
    return (_G.text(rel) or ""):find(part, 1, true) ~= nil
  end
  _G.heard = function(part)
    return F.said():find(part, 1, true) ~= nil
  end
  -- the current window is a float that says `part`
  _G.asks = function(part)
    return vim.api.nvim_win_get_config(0).relative ~= ""
      and table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find(part, 1, true)
        ~= nil
  end
  -- the tree is there and its cursor on the line of `name`
  _G.on = function(name)
    if vim.bo.filetype ~= "neo-tree" then
      return false
    end
    for i, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
      if l:find(name, 1, true) then
        vim.api.nvim_win_set_cursor(0, { i, 0 })
        return true
      end
    end
    return false
  end
  -- the tree is there and neo-tree has put its cursor on the node of `rel`
  _G.at = function(rel)
    if vim.bo.filetype ~= "neo-tree" then
      return false
    end
    -- the window is there before the tree is
    local tree = require("neo-tree.sources.manager").get_state("filesystem").tree
    local node = tree and tree:get_node()
    return node and vim.fs.normalize(node.path) == root .. "/" .. rel or false
  end
  -- neo-tree's input is open and holds `rel`, and nothing else
  _G.offers = function(rel)
    return vim.api.nvim_get_mode().mode == "i"
      and vim.trim(vim.api.nvim_get_current_line()):gsub("\\", "/") == rel
  end

  require("neo-tree").setup({
    enable_git_status = false,
    enable_diagnostics = false,
    log_level = "error",
    default_component_configs = { icon = { enabled = false } },
    filesystem = {
      use_libuv_file_watcher = false,
      -- `m` offers and takes the path from the root of the tree. Without it the path counts from the folder of a file,
      -- but from an open folder itself, whose name is then not offered.
      window = { mappings = { m = { "move", config = { show_path = "relative" } } } },
    },
  })
  require("neotree-fs-refactor").setup({ debounce_ms = 10 })
end

return M
