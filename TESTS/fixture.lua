-- TESTS/fixture.lua -- a throwaway project for the specs. Loaded with dofile() (it is no spec of its own).
--
-- Everything is written and read as bytes ("wb"/"rb"), and the working directory, which is what the
-- plugin takes for the project, is always a fresh temporary directory.

local F = { messages = {} }

local uv = vim.uv or vim.loop
local home = vim.fn.getcwd()
local real_notify = vim.notify

---@param path string
---@param bytes string
function F.write(path, bytes)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "wb"))
  f:write(bytes)
  f:close()
end

---@param path string
---@return string|nil bytes nil when the file is not there
function F.read(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local bytes = f:read("*a")
  f:close()
  return bytes
end

---A directory with `files`, without making it the working directory.
---@param files table<string, string> relative path -> bytes
---@return string dir
function F.dir(files)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  dir = vim.fs.normalize(assert(uv.fs_realpath(dir)))
  for path, bytes in pairs(files) do
    F.write(dir .. "/" .. path, bytes)
  end
  return dir
end

---A project with `files`: the working directory from here on; vim.notify is recorded in F.messages.
---@param files table<string, string>
---@return string dir
function F.project(files)
  local dir = F.dir(files)
  vim.fn.chdir(dir)
  F.messages = {}
  vim.notify = function(msg)
    F.messages[#F.messages + 1] = msg
  end
  return dir
end

---Rename on disk, then update the references as neo-tree's event would.
---@param old string absolute, or relative to the working directory
---@param new string
---@param opts table|nil user configuration
---@return Neotree.FSRefactor.Result
function F.rename(old, new, opts)
  local cwd = vim.fs.normalize(vim.fn.getcwd())
  local function abs(path)
    return (path:match("^/") or path:match("^%a:")) and path or cwd .. "/" .. path
  end
  old, new = abs(old), abs(new)
  vim.fn.mkdir(vim.fs.dirname(new), "p")
  assert(uv.fs_rename(old, new))
  local config = require("neotree-fs-refactor.config").setup(opts)
  local _, result = require("neotree-fs-refactor.core.refactor").rename_references(old, new, config)
  return result
end

---Run `fn` with the modules that handle paths loaded as if on `system`. For paths as text: the
---file system stays the one of this machine.
---@param system "windows"|"posix"
---@param fn fun()
function F.on(system, fn)
  local windows = system == "windows"
  local names = { "utils.path", "utils.scanner", "core.refactor" }
  local has, normalize, loaded = vim.fn.has, vim.fs.normalize, {}
  for i, name in ipairs(names) do
    names[i] = "neotree-fs-refactor." .. name
    loaded[i] = package.loaded[names[i]]
    package.loaded[names[i]] = nil
  end
  vim.fn.has = function(feature)
    if feature == "win32" or feature == "win64" then
      return windows and 1 or 0
    end
    return has(feature)
  end
  vim.fs.normalize = function(path, opts)
    return normalize(path, vim.tbl_extend("force", opts or {}, { win = windows }))
  end
  local ok, err = pcall(fn)
  vim.fn.has, vim.fs.normalize = has, normalize
  for i, name in ipairs(names) do
    package.loaded[name] = loaded[i]
  end
  if not ok then
    error(system .. ": " .. tostring(err), 0)
  end
end

---What was notified, with "/" in paths on every platform.
---@return string
function F.said()
  return (table.concat(F.messages, "\n"):gsub("\\", "/"))
end

---The file in a loaded buffer.
---@param path string absolute
---@return integer buf
function F.open(path)
  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  return buf
end

---@param buf integer
---@return string
function F.text(buf)
  return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

function F.done()
  vim.notify = real_notify
  vim.fn.chdir(home)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf) ~= "" then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end
end

return F
