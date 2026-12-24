---@module 'neotree-fs-refactor.core.request'
---@brief Works through renames one after the other, asking before each
---@description
--- A rename that comes in while the preview of an earlier one waits for its
--- answer waits, too. Its own preview is worked out only then: it depends on
--- what the earlier one changed ("a" -> "b", then "b" -> "c").

local refactor = require("neotree-fs-refactor.core.refactor")
local preview = require("neotree-fs-refactor.ui.preview")
local helpers = require("neotree-fs-refactor.utils.helpers")
local notify = require("neotree-fs-refactor.utils.notify")

local M = {}

---@type (fun(done: fun()))[]
local waiting = {}
local busy = false

local function next_job()
  while not busy do
    local job = table.remove(waiting, 1)
    if not job then
      return
    end
    busy = true
    local finished = false
    local function done()
      if finished then
        return
      end
      finished = true
      busy = false
      -- Not from in here: the answer comes from a keymap or an autocommand
      vim.schedule(next_job)
    end
    local ok, err = pcall(job, done)
    if not ok then
      notify.error("Updating the references failed: " .. tostring(err))
      done()
    end
  end
end

---@param plan Neotree.FSRefactor.Plan
---@return string "2 file(s), 3 line(s)"
local function size(plan)
  local lines = 0
  for _, entry in ipairs(plan.entries) do
    lines = lines + #entry.changes
  end
  return ("%d file(s), %d line(s)"):format(#plan.entries, lines)
end

---@param plan Neotree.FSRefactor.Plan
---@param why string
local function say_unchanged(plan, why)
  notify.warn(
    ("%s: no reference to %s was changed (%s would have been)"):format(
      why,
      vim.fn.fnamemodify(plan.old_path, ":~:."),
      size(plan)
    )
  )
end

---Update the references to a renamed or moved path; ask first unless the
---option `confirm` is false.
---@param operation "rename"|"move"
---@param old_path string
---@param new_path string
---@param config Neotree.FSRefactor.Config
---@param cwd string|nil Project (default: the working directory)
---@return nil
function M.rename(operation, old_path, new_path, config, cwd)
  cwd = cwd or vim.fn.getcwd()

  local function report(result)
    if config.notify_on_refactor then
      helpers.notify_refactor_result(operation, old_path, new_path, result)
    end
  end

  waiting[#waiting + 1] = function(done)
    if config.confirm == false then
      local _, result = refactor.rename_references(old_path, new_path, config, cwd)
      report(result)
      return done()
    end

    local plan = refactor.plan(old_path, new_path, config, cwd)
    if #plan.entries == 0 then
      if not plan.impossible then
        report({ files_changed = 0, lines_changed = 0, buffers_updated = 0 })
      end
      return done()
    end
    if #vim.api.nvim_list_uis() == 0 then
      say_unchanged(plan, "There is no UI to ask in (`confirm = false` updates without asking)")
      return done()
    end

    preview.open(plan, size(plan) .. " would change", function(accepted)
      if accepted then
        local ok, result = pcall(refactor.apply, plan, config)
        if ok then
          report(result)
        else
          notify.error("Updating the references failed: " .. tostring(result))
        end
      else
        say_unchanged(plan, "Cancelled")
      end
      done()
    end)
  end
  next_job()
end

---Warn about references to a deleted path, after the renames before it
---@param path string
---@param config Neotree.FSRefactor.Config
---@param cwd string|nil Project (default: the working directory)
---@return nil
function M.delete(path, config, cwd)
  cwd = cwd or vim.fn.getcwd()
  waiting[#waiting + 1] = function(done)
    local _, result = refactor.delete_references(path, config, cwd)
    if config.notify_on_refactor then
      helpers.notify_refactor_result("delete", path, nil, result)
    end
    done()
  end
  next_job()
end

---Drop what waits, and take an open preview as cancelled
---@return nil
function M.cancel_all()
  waiting = {}
  preview.close()
end

return M
