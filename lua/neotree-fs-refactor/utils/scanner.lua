---@module 'neotree-fs-refactor.utils.scanner'
---@brief Synchronous project scan for files referencing a renamed path
---@description
--- Finds files that plausibly reference a given path, restricted to the
--- renamed file's own language family (lua ← lua, .py ← .py, ts/js ← any of
--- ts/tsx/js/jsx). Uses ripgrep when available; falls back to a pure-Lua
--- recursive directory walk otherwise, so the plugin has no hard external
--- dependency.

local M = {}

local logger = require("neotree-fs-refactor.utils.logger")
local path_util = require("neotree-fs-refactor.utils.path")

--- Directories that are always skipped, whatever `ignore_patterns` says. The
--- value is the depth: nothing below a .git or a node_modules is the user's own
--- code, but lua/foo/build/ may well be. Only the one in the project root is
--- taken for the output of a build.
---@type table<string, "anywhere"|"root">
local SKIP_DIRS = {
  [".git"] = "anywhere",
  node_modules = "anywhere",
  dist = "root",
  build = "root",
}

---@param name string Name of a directory
---@param in_root boolean Whether it lies directly in the project root
---@return boolean
local function is_skipped_dir(name, in_root)
  local where = SKIP_DIRS[name]
  return where == "anywhere" or (where == "root" and in_root)
end

--- Whether a path is left alone: it lies in a directory that is always skipped,
--- or `ignore_patterns` covers it. The patterns are read like a .gitignore: one
--- without a slash holds for a name at any depth, one with a slash starts at
--- the project root, and what lies below an ignored directory is ignored.
---@param root string Project root
---@param path string
---@param config Neotree.FSRefactor.Config?
---@return boolean
function M.is_ignored(root, path, config)
  local patterns = config and config.ignore_patterns or {}
  root, path = path_util.normalize(root), path_util.normalize(path)
  if not vim.startswith(path, root .. "/") then
    return false
  end

  local names = vim.split(path:sub(#root + 2), "/", { plain = true })
  for i = 1, #names - 1 do
    if is_skipped_dir(names[i], i == 1) then
      return true
    end
  end
  for _, pattern in ipairs(patterns) do
    local glob = pattern:gsub("/+$", "")
    local anchored = glob:find("/", 1, true) ~= nil
    local ok, matcher = pcall(vim.glob.to_lpeg, (glob:gsub("^/", "")))
    if ok then
      for i, name in ipairs(names) do
        if matcher:match(anchored and table.concat(names, "/", 1, i) or name) then
          return true
        end
      end
    else
      logger.warn("Invalid pattern in ignore_patterns: " .. pattern)
    end
  end
  return false
end

--- `require("a/b")` names the same module as `require("a.b")`, and a/b/init.lua is `require("a.b")`.
---@param module string?
---@return string[]?
local function lua_needles(module)
  if not module then
    return nil
  end
  module = module:gsub("%.init$", "")
  local needles = { module }
  if module:find(".", 1, true) then
    needles[2] = module:gsub("%.", "/")
  end
  return needles
end

local SCRIPTS = { "py", "ts", "tsx", "js", "jsx" }

--- What can have relative imports of its own
local IMPORTING = { "py", "pyi", "ts", "tsx", "mts", "cts", "js", "jsx", "mjs", "cjs" }

--- Pick the search needles + extension whitelist for a rename, based on the
--- renamed file's own filetype.
---@param target_path string
---@return string[]? needles, string[]? extensions
local function scan_spec(target_path)
  local ft = path_util.get_filetype_from_extension(target_path)

  if ft == "lua" then
    local m = path_util.file_to_module(target_path)
    return lua_needles(m), { "lua" }
  elseif ft == "python" then
    local m = path_util.path_to_python_module(target_path)
    -- Its last name is in every import: "from .mod import x", "from . import mod",
    -- and "import pkg.mod" of a package below src/
    return m and { m:match("[^.]+$") }, { "py" }
  elseif ft:match("^typescript") or ft:match("^javascript") then
    local base = path_util.filename(target_path):gsub("%.[tj]sx?$", "")
    local needles = { base }
    if base == "index" then
      needles[2] = path_util.filename(path_util.parent(target_path))
    end
    return needles, { "ts", "tsx", "js", "jsx" }
  elseif not path_util.filename(target_path):find(".", 1, true) then
    -- Likely a directory rename (no extension to detect a language from; the
    -- filetype says nothing, a directory "tags" or "control" has one) — by the time this runs, target_path itself has usually already been
    -- moved away on disk, so its existence can't be checked here.
    -- file_to_module() dot-joins the *entire* path as a last resort when it
    -- finds no "lua/" marker, so it would misfire as a bogus "match" for any
    -- directory (e.g. a renamed Python package) if called unconditionally —
    -- only treat this as Lua when the path is actually under a lua/ tree.
    local unix = path_util.normalize(target_path)
    if unix:match("/lua/") or unix:match("^lua/") then
      local m = path_util.file_to_module(target_path)
      return lua_needles(m), { "lua" }
    end
  end

  return nil, nil
end

--- Scan via ripgrep (fixed-string, extension-filtered)
---@param root string
---@param needles string[]
---@param exts string[]
---@param max_file_size number
---@param start string Directory to search, root or one that was moved
---@return string[]
local function scan_with_rg(root, needles, exts, max_file_size, start)
  local cmd = { "rg", "--files-with-matches", "--fixed-strings", "--color=never" }
  cmd[#cmd + 1] = ("--max-filesize=%d"):format(max_file_size)
  for _, ext in ipairs(exts) do
    cmd[#cmd + 1] = "-g"
    cmd[#cmd + 1] = "*." .. ext
  end
  for dir, where in pairs(SKIP_DIRS) do
    cmd[#cmd + 1] = "-g"
    -- A leading slash: only the one in the root
    cmd[#cmd + 1] = (where == "root" and "!/" or "!") .. dir
  end
  for _, needle in ipairs(needles) do
    cmd[#cmd + 1] = "-e"
    cmd[#cmd + 1] = needle
  end
  cmd[#cmd + 1] = "--"
  cmd[#cmd + 1] = start

  -- Argv form (no shell in between): nothing to quote/escape, and no
  -- dependency on &shell being cmd.exe-compatible.
  -- cwd: ripgrep takes the root of a pattern from there, not from its argument.
  local result = vim.system(cmd, { text = true, cwd = root }):wait()
  if result.code > 1 then
    -- rg: 0 = matches, 1 = no matches, 2 = error. That includes a single
    -- directory it may not enter; what it found elsewhere still counts.
    logger.warn(
      ("ripgrep exited with code %d: %s"):format(result.code, vim.trim(result.stderr or ""))
    )
  end

  local files = {}
  for line in (result.stdout or ""):gmatch("[^\r\n]+") do
    files[#files + 1] = path_util.normalize(line)
  end
  return files
end

--- Cross-platform fallback with no external dependency: walk the tree and
--- grep each candidate-extension file for the needle as a plain substring.
---@param root string
---@param needles string[]
---@param exts string[]
---@param max_file_size number
---@param start string Directory to search, root or one that was moved
---@return string[]
local function scan_with_lua_walk(root, needles, exts, max_file_size, start)
  local ext_set = {}
  for _, e in ipairs(exts) do
    ext_set[e] = true
  end

  local files = {}

  local function has_match(file_path)
    local f = io.open(file_path, "r")
    if not f then
      return false
    end
    local content = f:read("*a")
    f:close()
    for _, needle in ipairs(needles) do
      if content and content:find(needle, 1, true) then
        return true
      end
    end
    return false
  end

  -- Symbolic links are not followed, as ripgrep does it: one can lead out of
  -- the project, or back into it without an end.
  local function walk(dir)
    local handle = vim.uv.fs_scandir(dir)
    while handle do
      local name, kind = vim.uv.fs_scandir_next(handle)
      if not name then
        return
      end

      local full = path_util.join(dir, name)
      if not kind or kind == "unknown" then
        kind = (vim.uv.fs_lstat(full) or {}).type
      end
      if kind == "directory" then
        if not is_skipped_dir(name, dir == root) and not name:match("^%.") then
          walk(full)
        end
      elseif kind == "file" then
        local ext = name:match("%.([%w]+)$")
        if ext and ext_set[ext] then
          local stat = vim.uv.fs_stat(full)
          if stat and stat.size <= max_file_size and has_match(full) then
            files[#files + 1] = full
          end
        end
      end
    end
  end

  walk(start)
  return files
end

---@param config Neotree.FSRefactor.Config?
---@return number bytes
local function size_limit(config)
  return config and config.max_file_size or (1024 * 1024)
end

---@param cwd string Project root
---@param needles string[]
---@param exts string[]
---@param config Neotree.FSRefactor.Config
---@param dir string Directory to search
---@return string[]
local function scan(cwd, needles, exts, config, dir)
  local files
  if vim.fn.executable("rg") == 1 then
    files = scan_with_rg(cwd, needles, exts, size_limit(config), dir)
  else
    logger.debug("ripgrep not found, using pure-Lua directory walk")
    files = scan_with_lua_walk(cwd, needles, exts, size_limit(config), dir)
  end
  return vim.tbl_filter(function(file)
    return not M.is_ignored(cwd, file, config)
  end, files)
end

--- Find files that plausibly reference `target_path`, scoped to its own
--- language family and to `cwd`.
---@param cwd string Directory to scan
---@param target_path string Path being renamed/moved
---@param config Neotree.FSRefactor.Config Plugin configuration
---@param is_directory boolean|nil It is a directory: what lies below it can be imported from any language
---@return string[] List of candidate file paths
function M.find_files_with_references(cwd, target_path, config, is_directory)
  local needles, exts = scan_spec(target_path)
  if is_directory then
    needles = vim.list_extend({ path_util.filename(target_path) }, needles or {})
    exts = vim.list_extend(vim.list_slice(SCRIPTS), exts or {})
  end
  if not needles or needles[1] == "" or not exts then
    logger.debug("No search pattern for " .. tostring(target_path) .. ", skipping scan")
    return {}
  end
  return scan(cwd, needles, exts, config, cwd)
end

--- The files at or below a moved path that may have relative imports of their own.
---@param cwd string Project root
---@param path string Where they are now
---@param config Neotree.FSRefactor.Config Plugin configuration
---@return string[] List of candidate file paths
function M.find_moved_files(cwd, path, config)
  local stat = vim.uv.fs_stat(path)
  if not stat then
    return {}
  end
  if stat.type == "directory" then
    return scan(cwd, { "import", "from", "require" }, IMPORTING, config, path)
  end
  local wanted = vim.list_contains(IMPORTING, path:match("%.(%w+)$"))
    and stat.size <= size_limit(config)
    and not M.is_ignored(cwd, path, config)
  return wanted and { path } or {}
end

return M
