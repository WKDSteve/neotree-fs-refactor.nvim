---@module 'neotree-fs-refactor.core.refactor'
---@brief Core refactoring logic for updating file references
---@description
--- This module handles the actual refactoring of file references across
--- buffers and project files. It supports various languages and import patterns.

local scanner = require("neotree-fs-refactor.utils.scanner")
local path_utils = require("neotree-fs-refactor.utils.path")
local moves = require("neotree-fs-refactor.core.moves")
local python_from = require("neotree-fs-refactor.core.python_from")

local M = {}
local api, fn, uv = vim.api, vim.fn, vim.uv
local str_fmt = string.format
local fnamemodify = fn.fnamemodify
local notify = require("neotree-fs-refactor.utils.notify")

---Stands for the new name when there is none: the path was deleted, and only
---the question whether a line refers to it is left. No line contains it.
local GONE = "\1"

---The project of the rename being worked on. Set by every entry point: a rename
---that had to wait for an answer may run after the working directory changed.
---@type string
local root = fn.getcwd()

---Whether a rename is one of a directory. It has usually happened already, so
---the new path is asked first; a deleted path has only its name left.
---@param old_path string
---@param new_path string|nil
---@return boolean
local function is_directory(old_path, new_path)
  local stat = new_path and uv.fs_stat(new_path) or uv.fs_stat(old_path)
  if stat then
    return stat.type == "directory"
  end
  return old_path:match("%.%w+$") == nil
end

---How a rename changes the names of Lua modules
---@param old_path string
---@param new_path string|nil nil: deleted
---@return (fun(name: string): string|nil)|nil rename New name of a required (dotted) one, nil when it is not affected
local function lua_module_rename(old_path, new_path)
  local directory = is_directory(old_path, new_path)
  local old_module = path_utils.require_name(old_path, directory)
  local new_module = new_path and path_utils.require_name(new_path, directory)
    or not new_path and GONE
  if not old_module or not new_module then
    return nil
  end

  -- "foo" is lua/foo.lua before it is lua/foo/init.lua: when that file is
  -- there, renaming the directory lua/foo does not concern require("foo").
  local exact = not (directory and uv.fs_stat(old_path .. ".lua"))

  -- lua/foo/init.lua is "foo" (or, rarely written, "foo.init"), again unless
  -- there is a lua/foo.lua.
  local function package_of(module, path)
    local package = path and module:match("^(.+)%.init$")
    return package and not uv.fs_stat(path_utils.parent(path) .. ".lua") and package or nil
  end
  local old_package = not directory and package_of(old_module, old_path) or nil
  local new_package = not directory and package_of(new_module, new_path) or nil

  return function(name)
    if name == old_module then
      if not exact then
        return nil
      end
      return old_package and new_module or new_package or new_module
    end
    if name == old_package then
      return new_package or new_module
    end
    -- What is nested under a renamed directory ("testfs.rem" ->
    -- "testfs.remolus") moves with it ("testfs.rem.da" ->
    -- "testfs.remolus.da"). Renaming lua/foo.lua leaves lua/foo/ alone.
    if directory and vim.startswith(name, old_module .. ".") then
      return new_module .. name:sub(#old_module + 1)
    end
    return nil
  end
end

-- The order in which "./foo" is looked for: foo.ts, ..., then foo/index.ts, ...
local SCRIPT_EXTENSIONS = { ".ts", ".tsx", ".d.ts", ".js", ".jsx" }

---Whether "./foo" means another file than the renamed one, which then stays:
---foo.js beside a foo.ts, or foo/index.ts beside a foo.ts.
---@param old_path string
---@param new_path string|nil nil: deleted
---@param specifier string How the importing file writes old_path
---@return boolean
local function answered_by_another(old_path, new_path, specifier)
  local function exists(path)
    return path ~= new_path and uv.fs_stat(path) ~= nil
  end

  local stem, ext = old_path:match("^(.*)(%.[tj]sx?)$")
  if stem then
    for _, other in ipairs(SCRIPT_EXTENSIONS) do
      if other == ext then
        break
      end
      if exists(stem .. other) then
        return true
      end
    end
  elseif not is_directory(old_path, new_path) then
    return false -- "./a.json": written with its extension
  end

  -- A directory or its index, imported by the name of the directory
  local directory = stem and stem:match("^(.+)/index$") or not stem and old_path
  if directory and not specifier:match("index$") then
    for _, other in ipairs(SCRIPT_EXTENSIONS) do
      if exists(directory .. other) then
        return true
      end
    end
  end
  return false
end

---The other ways to write an import of a script: with its extension, with the
---".js" that stands for a .ts file, or with "/index".
---@param old_path string
---@param new_path string|nil nil: deleted
---@param ref_file string The importing file
---@param was_dir string Its directory before the rename
---@param now_dir string Its directory after it
---@param new_rel string The new specifier in its short form
---@return table<string, string> written Old specifier -> new one
local function written_out(old_path, new_path, ref_file, was_dir, now_dir, new_rel)
  local written = {}
  local old_stem, old_ext = old_path:match("^(.*)(%.[tj]sx?)$")
  if not old_stem then
    return written
  end
  local new_stem, new_ext
  if new_path then
    new_stem, new_ext = new_path:match("^(.*)(%.[tj]sx?)$")
  end
  local old_file = path_utils.to_relative_file(old_path, was_dir)
  local new_file = new_path and path_utils.to_relative_file(new_path, now_dir) or GONE
  -- In TypeScript "./foo.js" also stands for a foo.ts, which then stays
  local meant_typescript = (old_ext == ".js" or old_ext == ".jsx")
    and ref_file:match("%.[mc]?tsx?$") ~= nil
    and (uv.fs_stat(old_stem .. ".ts") or uv.fs_stat(old_stem .. ".tsx")) ~= nil
  if not meant_typescript then
    written[old_file] = new_file
  end

  local function without_ext(file)
    return (file:gsub("%.[tj]sx?$", ""))
  end

  if old_ext == ".ts" or old_ext == ".tsx" then
    for _, ext in ipairs({ ".js", old_ext == ".tsx" and ".jsx" or nil }) do
      -- A file of that name is what is meant, then
      if not uv.fs_stat(old_stem .. ext) then
        local kept = (new_ext == ".ts" or new_ext == ".tsx") and without_ext(new_file) .. ext
        written[without_ext(old_file) .. ext] = kept or new_file
      end
    end
  end

  if old_stem:match("/index$") then
    local is_index = new_stem ~= nil and new_stem:match("/index$") ~= nil
    local short = without_ext(old_file)
    written[short] = is_index and without_ext(new_file) or new_rel
  end
  return written
end

---The specifiers of a script that mean a renamed file, or a deleted path
---@param old_path string
---@param new_path string|nil nil: deleted
---@param ref_file string The importing file
---@param was_dir string Its directory before the rename
---@param now_dir string Its directory after it
---@return table<string, string> written Old specifier -> new one
local function script_specifiers(old_path, new_path, ref_file, was_dir, now_dir)
  local old_rel = path_utils.to_relative_import(old_path, was_dir)
  local new_rel = new_path and path_utils.to_relative_import(new_path, now_dir) or GONE
  -- Part of a name here, but a separator or an escape in an import
  if
    old_rel == ""
    or new_rel == ""
    or old_rel:find("\\", 1, true)
    or new_rel:find("\\", 1, true)
  then
    return {}
  end
  local written = written_out(old_path, new_path, ref_file, was_dir, now_dir, new_rel)
  if not answered_by_another(old_path, new_path, old_rel) then
    written[old_rel] = new_rel
  end
  return written
end

---Get replacement patterns for specific filetype
---@param filetype string File type
---@param ref_file string Absolute path of the file being patched: a relative
---                       import starts there, not at old_path/new_path
---@param on_lost fun()|nil Called for an import that no name can express any more
---@return table[] patterns List of pattern configurations
local function get_patterns_for_filetype(filetype, ref_file, on_lost)
  local patterns = {}

  if filetype == "lua" then
    -- Lua require patterns
    table.insert(patterns, {
      replacer = function(line, old_path, new_path)
        if not line:find("require", 1, true) then
          return line
        end
        local rename = lua_module_rename(old_path, new_path)
        if not rename then
          return line
        end

        -- One pass over every `require "name"` / `require("name")`, comparing
        -- the name itself: the quotes and the spacing stay as they are (the
        -- call may sit inside a string, as in "<cmd>lua require('x')<CR>"),
        -- a rewritten name is not matched again ("foo" -> "foo.core" must not
        -- become "foo.core.core"), and no character of a file name is special.
        -- `require("a/b")` names the same module as `require("a.b")`.
        return (
          line:gsub(
            "(require%s*%(?%s*)([\"'])([^\"']*)([\"'])()",
            function(pre, open, name, close, after)
              if open ~= close or line:match("^%s*%.%.", after) then
                return nil -- built from a concatenation: not the whole name
              end
              local slashes = name:find("/", 1, true) ~= nil
              local renamed = rename(slashes and name:gsub("/", ".") or name)
              if not renamed then
                return nil
              end
              return pre .. open .. (slashes and renamed:gsub("%.", "/") or renamed) .. close
            end
          )
        )
      end,
    })
  elseif filetype:match("^typescript") or filetype:match("^javascript") then
    -- TypeScript/JavaScript import patterns
    -- Worked out at the first import and kept for the file: it asks the file system
    ---@type table<string, string>|nil
    local written
    ---@type Neotree.FSRefactor.Move|nil
    local move
    table.insert(patterns, {
      replacer = function(line, old_path, new_path)
        if
          not line:find("from", 1, true)
          and not line:find("import", 1, true)
          and not line:find("require", 1, true)
        then
          return line
        end
        if not written then
          local directory = new_path ~= nil and is_directory(old_path, new_path)
          move = new_path and moves.new(ref_file, old_path, new_path, directory) or nil
          local ref_dir = path_utils.parent(ref_file)
          local was_dir = move and move.was_dir or ref_dir
          local now_dir = move and move.now_dir or ref_dir
          written = directory and {}
            or script_specifiers(old_path, new_path, ref_file, was_dir, now_dir)
        end

        -- from "path", import "path" (either quote). The path is compared, not
        -- put into a pattern: no character of a file name is special.
        local function rename(pre, open, spec, close)
          local renamed = open == close
            and (written[spec] or move and moves.script_import(move, spec))
          return renamed and pre .. open .. renamed .. close or nil
        end
        line = line:gsub("(from%s+)([\"'])([^\"']*)([\"'])", rename)
        line = line:gsub("(import%s+)([\"'])([^\"']*)([\"'])", rename)

        -- require("path"), import("path"): the string has to be the whole argument
        local function call(pre, open, spec, close, after)
          if line:match("^%s*[),]", after) then
            return rename(pre, open, spec, close)
          end
          return nil
        end
        for _, word in ipairs({ "require", "import" }) do
          line = line:gsub("(%f[%w_$]" .. word .. "%s*%(%s*)([\"'])([^\"']*)([\"'])()", call)
        end

        return line
      end,
    })
  elseif filetype == "python" then
    -- Python import patterns
    ---@type Neotree.FSRefactor.Move|nil Kept for the file, like above
    local move
    ---@type Neotree.FSRefactor.OpenImport|nil A list of names that goes on in this line
    local open
    table.insert(patterns, {
      replacer = function(line, old_path, new_path)
        if not open and not line:find("import", 1, true) then
          return line
        end
        local old_module = path_utils.path_to_python_module(old_path, root)
        local new_module = new_path and path_utils.path_to_python_module(new_path, root)
          or not new_path and GONE
        if not move then
          -- A deleted file: any other name beside it finds what imports the old one
          local to = new_path or path_utils.parent(old_path) .. "/deleted_module__.py"
          local directory = new_path ~= nil and is_directory(old_path, new_path)
          move = moves.new(ref_file, old_path, to, directory)
        end

        local function lose()
          if on_lost then
            on_lost()
          end
        end

        ---@param name string
        ---@param from boolean Whether it stands in `from <name> import ...`
        ---@return string|nil new_name nil when it stays
        local function rename(name, from)
          if old_module and name == old_module then
            return new_module or nil
          end
          local renamed, lost
          if vim.startswith(name, ".") then
            renamed, lost = moves.python_relative_import(move, name, root)
          else
            renamed, lost = moves.python_absolute_import(move, name, root, from)
          end
          if lost then
            lose()
          end
          return renamed
        end

        -- from X import Y: Y is a name inside X, not a module of its own.
        -- `import utils` in `from foo import utils` is not the utils.py beside foo.
        local function imported_module(module, name)
          local imported, lost = moves.python_imported_module(move, module, name, root)
          if lost then
            lose()
          end
          return imported
        end
        if open then
          line, open = python_from.rewrite_further(line, open, imported_module, lose)
          return line
        end
        local rewritten, found
        rewritten, found, open = python_from.rewrite(line, function(name)
          return rename(name, true)
        end, imported_module, lose)
        if found then
          return rewritten
        end

        -- import X, import X as Y
        line = line:gsub("(%f[%w_]import%s+)([%w_%.\128-\255]+)()", function(pre, name, after)
          local whole = after > #line or line:match("^[%s,]", after)
          local renamed = whole and rename(name, false)
          return renamed and pre .. renamed or nil
        end)

        -- import a, X: the further names of the list, up to a comment or ";"
        local list, rest = line:match("^(%s*import%s[^#;]*)(.*)$")
        if list then
          list = list:gsub("(,%s*)([%w_%.\128-\255]+)()", function(pre, name, after)
            local whole = after > #list or list:match("^[%s,]", after)
            local renamed = whole and rename(name, false)
            return renamed and pre .. renamed or nil
          end)
          line = list .. rest
        end

        return line
      end,
    })
  end

  return patterns
end

---What replaces the path references in the lines of one file
---@param old_path string Path to replace
---@param new_path string|nil Replacement path, nil when the old one was deleted
---@param filetype string File type for context
---@param ref_file string Absolute path of the file being patched
---@param on_lost fun()|nil Called for an import that no name can express any more
---@return fun(line: string): string replace Line -> line with replacements applied
local function line_replacer(old_path, new_path, filetype, ref_file, on_lost)
  local patterns = get_patterns_for_filetype(filetype, ref_file, on_lost)
  return function(line)
    for _, pattern_info in ipairs(patterns) do
      line = pattern_info.replacer(line, old_path, new_path)
    end
    return line
  end
end

---One spelling for the file a path leads to, to compare a buffer with a file
---@param path string
---@return string
local function file_key(path)
  -- A real path: a directory "$NAME" is not the one the variable names
  return vim.fs.normalize(uv.fs_realpath(path) or path, { expand_env = false })
end

---A path the way the working directory spells it, when it lies in there:
---neo-tree may have come through a symbolic link, or write the drive letter
---of Windows differently.
---@param path string
---@return string path
---@return boolean inside Whether it lies in the working directory
local function in_cwd(path)
  path = path_utils.normalize(path)
  local cwd = path_utils.normalize(root)
  -- The path itself may be gone, its directory can be, too
  local dir, rest = path, ""
  while not uv.fs_stat(dir) and path_utils.parent(dir) ~= dir do
    rest = "/" .. path_utils.filename(dir) .. rest
    dir = path_utils.parent(dir)
  end
  local real, real_cwd = file_key(dir) .. rest, file_key(cwd)
  for _, pair in ipairs({ { path, cwd }, { real, real_cwd } }) do
    if vim.startswith(pair[1], pair[2] .. "/") then
      return cwd .. pair[1]:sub(#pair[2] + 1), true
    end
  end
  return path, not path_utils.is_absolute(path)
end

---Whether a buffer shows a file: no scratch or preview buffer, and not a
---version of a file from somewhere else (gitsigns://, fugitive://, ...)
---@param bufnr integer
---@return boolean
local function is_file_buffer(bufnr)
  local name = api.nvim_buf_get_name(bufnr)
  return name ~= ""
    and not name:match("^%a[%w+.-]+://")
    and api.nvim_get_option_value("buftype", { buf = bufnr }) == ""
end

---The lines of a text a rename changes
---@param lines string[]
---@param old_path string
---@param new_path string
---@param ft string
---@param ref_file string
---@param lost table<string, boolean> Gets ref_file when no name can express one of its imports any more
---@return Neotree.FSRefactor.Change[]
local function find_changes(lines, old_path, new_path, ft, ref_file, lost)
  local changes = {}
  local replace = line_replacer(old_path, new_path, ft, ref_file, function()
    lost[ref_file] = true
  end)
  for row, line in ipairs(lines) do
    local new_line = replace(line)
    if new_line ~= line then
      -- Without the CR of a CRLF file: a buffer on the same file has none
      changes[#changes + 1] =
        { row = row, old = (line:gsub("\r$", "")), new = (new_line:gsub("\r$", "")) }
    end
  end
  return changes
end

---Put changes into a text, provided every line still is what it was when the
---changes were worked out. Whatever else has changed since stays.
---@param lines string[] Modified in place
---@param changes Neotree.FSRefactor.Change[]
---@return boolean ok
local function put_changes(lines, changes)
  for _, change in ipairs(changes) do
    local line = lines[change.row]
    if not line or line:gsub("\r$", "") ~= change.old then
      return false
    end
  end
  for _, change in ipairs(changes) do
    lines[change.row] = change.new .. (lines[change.row]:match("\r$") or "")
  end
  return true
end

---What a rename changes in the loaded buffers
---@param old_path string Original path
---@param new_path string New path
---@param config Neotree.FSRefactor.Config Configuration
---@param lost table<string, boolean> See find_changes()
---@return Neotree.FSRefactor.Entry[] entries
---@return table<string, boolean> seen file_key of every buffer looked at
local function plan_buffers(old_path, new_path, config, lost)
  local entries, seen = {}, {}

  for _, bufnr in ipairs(api.nvim_list_bufs()) do
    if
      api.nvim_buf_is_loaded(bufnr)
      and is_file_buffer(bufnr)
      and api.nvim_get_option_value("modifiable", { buf = bufnr })
    then
      local buf_path = api.nvim_buf_get_name(bufnr)
      local ft = api.nvim_get_option_value("filetype", { buf = bufnr })
      if ft == "" then
        -- Loaded without filetype detection, by bufload() for example
        ft = path_utils.get_filetype_from_extension(buf_path)
      end
      seen[file_key(buf_path)] = true

      -- Skip if filetype not in config
      if config.file_types[ft] and not scanner.is_ignored(root, buf_path, config) then
        local lines = api.nvim_buf_get_lines(bufnr, 0, -1, false)
        local ref_file = in_cwd(buf_path)
        local changes = find_changes(lines, old_path, new_path, ft, ref_file, lost)
        if #changes > 0 then
          entries[#entries + 1] = { path = buf_path, buffer = true, changes = changes }
        end
      end
    end
  end

  return entries, seen
end

---Read a file as bytes
---@param path string
---@return string|nil content
---@return string|nil err
local function read_bytes(path)
  local file, open_err = io.open(path, "rb")
  if not file then
    return nil, open_err
  end
  local content, read_err = file:read("*a")
  file:close()
  return content, read_err
end

---Replace the content of an existing file. It is overwritten in place, not
---truncated first: links, owner and mode stay, and when the disk is full the
---old content is still there to be put back.
---@param path string
---@param content string
---@param old_content string
---@return boolean ok
---@return string|nil err
local function write_bytes(path, content, old_content)
  local fd, open_err = uv.fs_open(path, "r+", 0)
  if not fd then
    return false, open_err
  end
  local written, err = uv.fs_write(fd, content, 0)
  local ok = written == #content
  if ok then
    ok, err = uv.fs_ftruncate(fd, #content)
  end
  if not ok then
    uv.fs_write(fd, old_content, 0)
    uv.fs_ftruncate(fd, #old_content)
  end
  uv.fs_close(fd)
  return ok == true, not ok and (err or "short write") or nil
end

---Split the content of a file into lines. As bytes, not with
---vim.fn.readfile/writefile: those drop the CR of every line and the BOM, and
---add a newline at the end of a file without one.
---@param content string
---@return string[] lines
---@return string bom
local function split_lines(content)
  local bom = content:sub(1, 3) == "\239\187\191" and content:sub(1, 3) or ""
  return vim.split(content:sub(#bom + 1), "\n", { plain = true }), bom
end

---What a rename changes in a file on disk
---@param file_path string Path to file
---@param old_path string Original path to replace
---@param new_path string New path
---@param config Neotree.FSRefactor.Config Configuration
---@param lost table<string, boolean> See find_changes()
---@return Neotree.FSRefactor.Entry|nil entry
---@return string|nil err Why the file could not be looked at
local function plan_file(file_path, old_path, new_path, config, lost)
  local ft = path_utils.get_filetype_from_extension(file_path)
  if not config.file_types[ft] then
    return nil
  end
  local content, read_err = read_bytes(file_path)
  if not content then
    return nil, read_err or "cannot be read"
  end
  local changes = find_changes(split_lines(content), old_path, new_path, ft, file_path, lost)
  return #changes > 0 and { path = file_path, buffer = false, changes = changes } or nil
end

local CHANGED = "changed in the meantime"

---@param entry Neotree.FSRefactor.Entry
---@return string|nil err Why the file was not updated
local function apply_to_file(entry)
  local content, read_err = read_bytes(entry.path)
  if not content then
    return read_err or "cannot be read"
  end
  local lines, bom = split_lines(content)
  if not put_changes(lines, entry.changes) then
    return CHANGED
  end
  local ok, write_err = write_bytes(entry.path, bom .. table.concat(lines, "\n"), content)
  return not ok and (write_err or "cannot be written") or nil
end

---Whether the text of a buffer is what its file contains. If it is not, saving
---the buffer would write more than the references: unsaved changes of the user,
---or an old state over what another program wrote.
---@param bufnr integer
---@return boolean
local function is_saved(bufnr)
  local bo = vim.bo[bufnr]
  local content = not bo.modified and read_bytes(api.nvim_buf_get_name(bufnr))
  if not content then
    return false
  end
  local eol = ({ dos = "\r\n", mac = "\r" })[bo.fileformat] or "\n"
  local lines = api.nvim_buf_get_lines(bufnr, 0, -1, false)
  for i, line in ipairs(lines) do
    lines[i] = line:gsub("\n", "\0") -- how Neovim keeps a NUL
  end
  local text = (bo.bomb and "\239\187\191" or "")
    .. table.concat(lines, eol)
    .. (bo.endofline and eol or "")
  if bo.fileencoding ~= "" and bo.fileencoding ~= "utf-8" then
    text = vim.iconv(text, "utf-8", bo.fileencoding)
  end
  return text == content or (content == "" and #lines == 1 and lines[1] == "")
end

---@param bufnr integer
---@param entry Neotree.FSRefactor.Entry
---@param config Neotree.FSRefactor.Config Configuration
---@return string|nil err Why the buffer was not updated
local function apply_to_buffer(bufnr, entry, config)
  if not put_changes(api.nvim_buf_get_lines(bufnr, 0, -1, false), entry.changes) then
    return CHANGED
  end
  local save = config.auto_save and is_saved(bufnr)
  for _, change in ipairs(entry.changes) do
    api.nvim_buf_set_lines(bufnr, change.row - 1, change.row, false, { change.new })
  end

  -- Auto-save if configured
  if save then
    api.nvim_buf_call(bufnr, function()
      vim.cmd("silent! write")
    end)
  end
  if config.auto_save and api.nvim_get_option_value("modified", { buf = bufnr }) then
    notify.warn(
      str_fmt(
        "Not saved: %s (%s)",
        fnamemodify(entry.path, ":~:."),
        save and "cannot be written" or "it had other unsaved changes, or its file changed on disk"
      )
    )
  end
  return nil
end

---Whether a file on disk refers to a path
---@param file_path string Path to file
---@param target_path string
---@param config Neotree.FSRefactor.Config Configuration
---@return boolean
local function refers_to(file_path, target_path, config)
  local ft = path_utils.get_filetype_from_extension(file_path)
  local content = config.file_types[ft] and read_bytes(file_path)
  local replace = line_replacer(target_path, nil, ft, file_path)
  for _, line in ipairs(content and vim.split(content, "\n", { plain = true }) or {}) do
    if replace(line) ~= line then
      return true
    end
  end
  return false
end

---Whether a rename takes the name away that a path was required or imported by
---@param old_path string
---@param new_path string
---@return boolean
local function loses_its_name(old_path, new_path)
  local directory = is_directory(old_path, new_path)
  if path_utils.require_name(old_path, directory) then
    return path_utils.require_name(new_path, directory) == nil
  end
  if path_utils.path_to_python_module(old_path, root) then
    return path_utils.path_to_python_module(new_path, root) == nil
  end
  local function has_backslash(path)
    return path_utils.relative(root, path):find("\\", 1, true) ~= nil
  end
  return has_backslash(new_path) and not has_backslash(old_path)
end

---Warn about files that refer to a path
---@param files string[]
---@param path string
---@param message string Format with the number of files and the path
local function warn_of_files(files, path, message)
  if #files == 0 then
    return
  end

  local names = vim.tbl_map(function(file_path)
    return "  " .. fnamemodify(file_path, ":~:.")
  end, files)
  notify.warn(
    str_fmt(message, #files, fnamemodify(path, ":~:.")) .. "\n" .. table.concat(names, "\n")
  )
end

---Warn about the project files that refer to a path
---@param path string
---@param config Neotree.FSRefactor.Config Configuration
---@param message string Format with the number of files and the path
local function warn_of_references(path, config, message)
  local files = vim.tbl_filter(function(file_path)
    return refers_to(file_path, path, config)
  end, scanner.find_files_with_references(root, path, config))
  warn_of_files(files, path, message)
end

---The project files a rename may change: those that may refer to the path, and
---those that were moved into another directory themselves
---@param old_path string
---@param new_path string
---@param config Neotree.FSRefactor.Config
---@return string[]
local function project_files(old_path, new_path, config)
  local directory = is_directory(old_path, new_path)
  local files = scanner.find_files_with_references(root, old_path, config, directory)
  if path_utils.parent(old_path) == path_utils.parent(new_path) then
    return files
  end
  local seen = {}
  for _, file_path in ipairs(files) do
    seen[file_path] = true
  end
  local at = uv.fs_stat(new_path) and new_path or old_path
  for _, file_path in ipairs(scanner.find_moved_files(root, at, config)) do
    if not seen[file_path] then
      files[#files + 1] = file_path
    end
  end
  return files
end

---Work out what a rename changes, without changing anything. Warns about what
---cannot be updated.
---@param old_path string Original file path
---@param new_path string New file path
---@param config Neotree.FSRefactor.Config Plugin configuration
---@param cwd string|nil Project (default: the working directory)
---@return Neotree.FSRefactor.Plan
function M.plan(old_path, new_path, config, cwd)
  root = cwd or fn.getcwd()

  -- Normalize paths
  local inside
  old_path, inside = in_cwd(old_path)
  new_path = in_cwd(new_path)

  ---@type Neotree.FSRefactor.Plan
  local plan =
    { old_path = old_path, new_path = new_path, entries = {}, candidates = 0, impossible = false }
  if old_path == new_path then
    return plan
  end

  -- Moved out of lua/, or renamed to "b.old.lua" or "my-mod.py": there is no
  -- name to write into the references, so they stay as they are.
  if inside and loses_its_name(old_path, new_path) then
    warn_of_references(
      old_path,
      config,
      "%d file(s) still reference %s, and its new path cannot be required"
    )
    plan.impossible = true
    return plan
  end

  -- Open buffers first
  local seen
  ---@type table<string, boolean>
  local lost = {}
  plan.entries, seen = plan_buffers(old_path, new_path, config, lost)

  -- The project is the working directory. A module of another project is not
  -- what is required here, even when it has the same name.
  if not inside then
    notify.warn(
      str_fmt(
        "%s is outside of the working directory: only open buffers are updated",
        fnamemodify(old_path, ":~:.")
      )
    )
    return plan
  end

  -- Then the project files
  local files = project_files(old_path, new_path, config)
  plan.candidates = #files

  for _, file_path in ipairs(files) do
    -- Skip if already open in buffer (already handled). Not fn.bufnr(): it
    -- takes a pattern, "[x].lua" does not find itself and "x.lua" finds
    -- "x.lua.bak".
    if not seen[file_key(file_path)] then
      local entry, err = plan_file(file_path, old_path, new_path, config, lost)
      if err then
        notify.warn(str_fmt("Not updated: %s (%s)", fnamemodify(file_path, ":~:."), err))
      end
      plan.entries[#plan.entries + 1] = entry
    end
  end

  local unnamed = vim.tbl_keys(lost)
  table.sort(unnamed)
  warn_of_files(
    unnamed,
    old_path,
    "%d file(s) have Python imports that cannot be updated after moving %s"
  )
  return plan
end

---Carry out a plan. A file is compared with the plan again: one that was
---changed since, opened with unsaved changes, or cannot be written is left out
---and named.
---@param plan Neotree.FSRefactor.Plan
---@param config Neotree.FSRefactor.Config Plugin configuration
---@return Neotree.FSRefactor.Result
function M.apply(plan, config)
  local result = { files_changed = 0, lines_changed = 0, buffers_updated = 0 }

  -- As it is now: a file of the plan may have been opened or closed since
  local loaded = {}
  for _, bufnr in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(bufnr) and is_file_buffer(bufnr) then
      loaded[file_key(api.nvim_buf_get_name(bufnr))] = bufnr
    end
  end

  for _, entry in ipairs(plan.entries) do
    local bufnr = loaded[file_key(entry.path)]
    local in_buffer = bufnr ~= nil and api.nvim_get_option_value("modifiable", { buf = bufnr })
    local err
    if in_buffer then
      err = apply_to_buffer(bufnr, entry, config)
    elseif bufnr and api.nvim_get_option_value("modified", { buf = bufnr }) then
      err = "it has unsaved changes"
    else
      err = apply_to_file(entry)
    end

    if err then
      notify.warn(str_fmt("Not updated: %s (%s)", fnamemodify(entry.path, ":~:."), err))
    else
      local count = in_buffer and "buffers_updated" or "files_changed"
      result[count] = result[count] + 1
      result.lines_changed = result.lines_changed + #entry.changes
      notify.debug(
        str_fmt(
          "[neotree-fs-refactor] Updated: %s (%d lines)",
          fnamemodify(entry.path, ":~:."),
          #entry.changes
        )
      )
    end
  end

  return result
end

---Update references when a file is renamed, without asking (core.request asks)
---@param old_path string Original file path
---@param new_path string New file path
---@param config Neotree.FSRefactor.Config Plugin configuration
---@param cwd string|nil Project (default: the working directory)
---@return boolean success Whether the operation succeeded
---@return Neotree.FSRefactor.Result|nil result Refactoring statistics
function M.rename_references(old_path, new_path, config, cwd)
  local progress = config.notify_on_refactor ~= false
  if progress then
    notify.info(
      string.format(
        "Refactoring:\n  File: %s → %s\n  Module: %s → %s",
        vim.fn.fnamemodify(old_path, ":~:."),
        vim.fn.fnamemodify(new_path, ":~:."),
        path_utils.file_to_module(old_path),
        path_utils.file_to_module(new_path)
      )
    )
  end
  local plan = M.plan(old_path, new_path, config, cwd)
  if progress then
    notify.info(str_fmt("Found %d files with potential references", plan.candidates))
  end
  return true, M.apply(plan, config)
end

---Update references when a file is moved
---@param old_path string Original file path
---@param new_path string New file path
---@param config Neotree.FSRefactor.Config Plugin configuration
---@return boolean success Whether the operation succeeded
---@return Neotree.FSRefactor.Result|nil result Refactoring statistics
function M.move_references(old_path, new_path, config)
  -- File move is essentially the same as rename
  return M.rename_references(old_path, new_path, config)
end

---Handle references when a file is deleted
---@param deleted_path string Path to deleted file
---@param config Neotree.FSRefactor.Config Plugin configuration
---@param cwd string|nil Project (default: the working directory)
---@return boolean success Whether the operation succeeded
---@return Neotree.FSRefactor.Result|nil result Refactoring statistics
function M.delete_references(deleted_path, config, cwd)
  root = cwd or fn.getcwd()
  local result = {
    files_changed = 0,
    lines_changed = 0,
    buffers_updated = 0,
  }

  local inside
  deleted_path, inside = in_cwd(deleted_path)
  if not inside then
    return true, result
  end

  -- Find all references to deleted file
  warn_of_references(
    deleted_path,
    config,
    "[neotree-fs-refactor] Warning: %d file(s) still reference deleted file: %s"
  )

  return true, result
end

return M
