---@module 'neotree-fs-refactor.ui.preview'
---@brief Shows what a rename would change and asks whether to do it
---@description
--- A float of its own instead of vim.fn.confirm(): the list can be scrolled and
--- searched. Every way out except the one key means "cancel", closing the window
--- as well as <CR>. That key is a capital Y: the float takes the focus while the
--- user may still be typing in neo-tree, where y is a mapping.

local M = {}

local api = vim.api
local NS = api.nvim_create_namespace("neotree-fs-refactor.preview")
local CANCEL_KEYS = { "q", "n", "<Esc>", "<CR>", "<C-c>" }
local HINT = "Y: change them    q, <Esc>, <CR>: cancel"
local MAX_BYTES = 160

---@type integer|nil
local current

---The part of a pair of lines around what differs: a minified file is one line
---@param old string
---@param new string
---@return string old
---@return string new
local function excerpt(old, new)
  local first = 1
  while first <= #old and old:byte(first) == new:byte(first) do
    first = first + 1
  end

  local function cut(line)
    if #line <= MAX_BYTES then
      return line
    end
    local from = math.max(1, math.min(first - 60, #line))
    from = from + vim.str_utf_start(line, from)
    local to = math.min(#line, from + MAX_BYTES)
    to = to + vim.str_utf_end(line, to)
    return (from > 1 and "…" or "") .. line:sub(from, to) .. (to < #line and "…" or "")
  end
  return cut(old), cut(new)
end

---@param plan Neotree.FSRefactor.Plan
---@param summary string
---@return string[] lines
---@return table<integer, string> highlights Line number -> highlight group
local function render(plan, summary)
  local function short(path)
    return vim.fn.fnamemodify(path, ":~:.")
  end
  local lines = { ("%s → %s"):format(short(plan.old_path), short(plan.new_path)), summary, HINT }
  local highlights = { [1] = "Title", [3] = "Comment" }

  for _, entry in ipairs(plan.entries) do
    lines[#lines + 1] = ""
    lines[#lines + 1] = short(entry.path) .. (entry.buffer and "  (open buffer)" or "")
    highlights[#lines] = "Directory"
    for _, change in ipairs(entry.changes) do
      local old, new = excerpt(change.old, change.new)
      lines[#lines + 1] = ("%5d - %s"):format(change.row, old)
      highlights[#lines] = "DiffDelete"
      lines[#lines + 1] = ("%5s + %s"):format("", new)
      highlights[#lines] = "DiffAdd"
    end
  end
  for i, line in ipairs(lines) do
    lines[i] = line:gsub("\n", " ")
  end
  return lines, highlights
end

---@param plan Neotree.FSRefactor.Plan
---@param summary string How much would change
---@param answer fun(accepted: boolean) Called once
---@return nil
function M.open(plan, summary, answer)
  local lines, highlights = render(plan, summary)
  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  for row, group in pairs(highlights) do
    api.nvim_buf_set_extmark(buf, NS, row - 1, 0, { line_hl_group = group })
  end
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  width = math.max(1, math.min(width + 1, vim.o.columns - 4))
  local height = math.max(1, math.min(#lines, vim.o.lines - vim.o.cmdheight - 4))

  local opened, win = pcall(api.nvim_open_win, buf, true, {
    relative = "editor",
    row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - width) / 2) - 1),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " Update references? ",
  })
  if not opened then -- in the command-line window, for example
    if api.nvim_buf_is_valid(buf) then
      api.nvim_buf_delete(buf, { force = true })
    end
    error(win, 0)
  end
  vim.wo[win].wrap = false
  vim.cmd.stopinsert()
  current = buf

  local accepted = false
  api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    once = true,
    callback = function()
      if current == buf then
        current = nil
      end
      -- Not from in here: a buffer is just being removed
      vim.schedule(function()
        answer(accepted)
      end)
    end,
  })

  local function map(key, value)
    vim.keymap.set("n", key, function()
      accepted = value
      M.close()
    end, { buffer = buf, nowait = true, silent = true })
  end
  map("Y", true)
  for _, key in ipairs(CANCEL_KEYS) do
    map(key, false)
  end
end

---Close an open preview: its answer is "cancel", unless Y was pressed
---@return nil
function M.close()
  if current and api.nvim_buf_is_valid(current) then
    api.nvim_buf_delete(current, { force = true })
  end
end

return M
