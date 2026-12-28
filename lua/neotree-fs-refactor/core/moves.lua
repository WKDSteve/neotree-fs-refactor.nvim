---@module 'neotree-fs-refactor.core.moves'
---@brief What a rename or a move means for one import of one file
---@description
--- An import is read as the path it leads to from where its file was, that path
--- is carried through the move, and the import is written again from where the
--- file is now. This covers the files below a moved directory as well as the
--- relative imports of a file that was moved itself. An import that still leads
--- to the right path is left as it is written.

local path_utils = require("neotree-fs-refactor.utils.path")

local M = {}
local uv = vim.uv

---What an import without an extension may stand for
local SCRIPT_EXTENSIONS = { ".ts", ".tsx", ".d.ts", ".js", ".jsx" }

---@class Neotree.FSRefactor.Move
---@field old_path string
---@field new_path string
---@field directory boolean Whether a directory was renamed
---@field at string Where the renamed path is right now
---@field was_dir string Directory of the importing file before the rename
---@field now_dir string Directory of the importing file after it
---@field starts { [1]: string, [2]: string }|false|nil See name_starts()

---@param path string|nil
---@return boolean
local function exists(path)
  return path ~= nil and uv.fs_stat(path) ~= nil
end

---The part of a path below a directory, with its leading "/"; "" for the directory itself
---@param path string
---@param dir string
---@return string|nil rest nil when it lies elsewhere
local function rest_below(path, dir)
  if path == dir then
    return ""
  end
  return vim.startswith(path, dir .. "/") and path:sub(#dir + 1) or nil
end

---A rename, seen from one importing file. Its path may be the one after the
---rename (as usual) or the one before it (a buffer that kept its name).
---@param ref_file string
---@param old_path string
---@param new_path string
---@param directory boolean
---@return Neotree.FSRefactor.Move
function M.new(ref_file, old_path, new_path, directory)
  local was = path_utils.normalize(ref_file)
  local now = was
  local below_new, below_old = rest_below(now, new_path), rest_below(was, old_path)
  if below_new then
    was = old_path .. below_new
  elseif below_old then
    now = new_path .. below_old
  end
  return {
    old_path = old_path,
    new_path = new_path,
    directory = directory,
    at = exists(new_path) and new_path or old_path,
    was_dir = path_utils.parent(was),
    now_dir = path_utils.parent(now),
  }
end

---Where a path below a renamed directory is after the rename
---@param move Neotree.FSRefactor.Move
---@param path string
---@return string|nil new_path nil when the rename does not move it
local function carried(move, path)
  local rest = move.directory and rest_below(path, move.old_path)
  return rest and rest ~= "" and move.new_path .. rest or nil
end

---Whether a script import leads somewhere
---@param path string|nil
---@return boolean
local function is_script_target(path)
  if not path then
    return false
  end
  if exists(path) then
    return true
  end
  for _, ext in ipairs(SCRIPT_EXTENSIONS) do
    if exists(path .. ext) then
      return true
    end
  end
  -- "./foo.js" may stand for a foo.ts, "./foo.mjs" for a foo.mts
  local stem, kind = path:match("^(.*)%.([mc]?)jsx?$")
  return stem ~= nil and (exists(stem .. "." .. kind .. "ts") or exists(stem .. ".tsx"))
end

---Whether a script beside a directory has its name: "./foo" is foo.ts before foo/index.ts
---@param directory string
---@return boolean
local function has_script_beside(directory)
  for _, ext in ipairs(SCRIPT_EXTENSIONS) do
    if exists(directory .. ext) then
      return true
    end
  end
  return false
end

---The new form of a relative import of a script
---@param move Neotree.FSRefactor.Move
---@param spec string What stands between the quotes
---@return string|nil new_spec nil when it stays
function M.script_import(move, spec)
  if not ("/" .. spec .. "/"):match("^/%.%.?/") or spec:find("\\", 1, true) then
    return nil -- a package or an alias; a backslash starts an escape
  end
  local target = path_utils.resolve(move.was_dir, spec)
  if not target then
    return nil
  end

  local means_directory = ("/" .. spec):match("/%.?%.?$") ~= nil
  local new_target = carried(move, target)
  if move.directory and target == move.old_path then
    if means_directory or not has_script_beside(move.old_path) then
      new_target = move.new_path
    end
  end

  local now_leads_to = path_utils.resolve(move.now_dir, spec)
  if now_leads_to == (new_target or target) then
    return nil
  end
  -- A language server may have been faster, or the imported file was moved in
  -- the same go: then the import is right where it stands now.
  if not new_target and not is_script_target(target) and is_script_target(now_leads_to) then
    return nil
  end

  target = new_target or target
  local rel = path_utils.relpath(move.now_dir, target)
  if not rel then
    return nil
  end
  if not means_directory and ("/" .. rel):match("/%.%.?$") then
    -- "." and ".." only mean a directory, "../foo" can be foo.ts beside it
    rel = rel .. "/../" .. path_utils.filename(target)
    rel = rel:gsub("^%./", "")
  end
  if rel ~= "." and rel ~= ".." and not vim.startswith(rel, "../") then
    rel = "./" .. rel
  end
  if spec:sub(-1) == "/" then
    rel = rel .. "/"
  end
  return not rel:find("[\\\"'`]") and rel or nil
end

---The path a Python module name stands for: without ".py" and "/__init__"
---@param path string
---@return string
local function module_stem(path)
  return (path:gsub("%.py$", ""):gsub("/__init__$", ""))
end

---@param directory string
---@return boolean
local function is_package(directory)
  return exists(directory .. "/__init__.py")
end

---@param directory string
---@return boolean
local function holds_modules(directory)
  for name in vim.fs.dir(directory) do
    if name:match("%.py$") then
      return true
    end
  end
  return false
end

---The names a path is reached by from a directory
---@param directory string
---@param path string
---@return string|nil names Dotted, nil when it is not below the directory or cannot be named
local function names_below(directory, path)
  return path_utils.path_to_python_module(path .. ".py", directory)
end

---The directory the absolute names of a path start at when that is not the
---project: the innermost "src", or one with a pyproject.toml or setup.py.
---@param path string
---@param root string
---@return string|nil source
---@return string|nil scope Directory of the files that import from there
local function source_root(path, root)
  local dir = path_utils.parent(path)
  while rest_below(dir, root) and dir ~= root do
    if path_utils.filename(dir) == "src" then
      return dir, path_utils.parent(dir)
    elseif exists(dir .. "/pyproject.toml") or exists(dir .. "/setup.py") then
      return dir, dir
    end
    dir = path_utils.parent(dir)
  end
  return nil
end

---The absolute name of a module. A package tells where its names start: at the
---outermost directory with an __init__.py. Otherwise that is the project.
---@param path string
---@param package string The directory the module lies in, or the package itself
---@param root string
---@return string|nil
local function absolute_name(path, package, root)
  if not is_package(package) then
    return names_below(source_root(path, root) or root, path)
  end
  local parent = path_utils.parent(package)
  while is_package(parent) and parent ~= package do
    package, parent = parent, path_utils.parent(parent)
  end
  return names_below(parent, path)
end

---Where the module or package of a relative import is after the rename
---@param move Neotree.FSRefactor.Move
---@param target string Its path before, without ".py"
---@param named boolean Whether the import names it (not only dots)
---@return string|nil new_target nil when the rename does not move it
local function carried_module(move, target, named)
  if move.directory then
    if target == move.old_path then
      -- A package comes before a module of the same name, a plain directory after it
      local module_beside = named and not is_package(move.at) and exists(target .. ".py")
      return not module_beside and move.new_path or nil
    end
    return carried(move, target)
  end
  -- An __init__.py that moves alone leaves the modules beside it where they are
  local is_module = named
    and target .. ".py" == move.old_path
    and move.new_path:match("%.py$") ~= nil
    and not is_package(target)
  return is_module and module_stem(move.new_path) or nil
end

---The name a file imports a module or package by with leading dots, or its
---absolute name when no package holds both
---@param move Neotree.FSRefactor.Move
---@param target string Where it is after the rename, without ".py"
---@param base string Where the dots of the import led to, after the rename
---@param package string The directory the module lies in, or the package itself
---@param named boolean Whether the import names it (not only dots)
---@param root string
---@return string|nil name nil when there is none
local function dotted_name(move, target, base, package, named, root)
  -- The innermost directory that holds both. "from . import foo" is not
  -- "from ..foo import foo": a module is named from the directory it lies in.
  local common = move.now_dir
  while not rest_below(target, common) and path_utils.parent(common) ~= common do
    common = path_utils.parent(common)
  end
  if common == target and named and exists(target .. ".py") then
    common = path_utils.parent(target)
  end

  -- Dots only lead through packages. What the import went through before was one.
  local in_package = rest_below(common, base) ~= nil or is_package(common)
  if not in_package and (is_package(package) or not rest_below(common, root) or common == root) then
    return absolute_name(target, package, root)
  end

  local below = ""
  if common ~= target then
    local found = names_below(common, target)
    if not found then
      return nil
    end
    below = found
  end
  local _, depth = move.now_dir:sub(#common + 1):gsub("/", "")
  return ("."):rep(depth + 1) .. below
end

---Where the module of a relative import is
---@param dir string Directory of the importing file
---@param name string ".", "..pkg.mod"
---@return string|nil target Its path, without ".py"
---@return string|nil base Where the dots alone lead to
local function relative_target(dir, name)
  local dots, names = name:match("^(%.+)(.*)$")
  local up = ("../"):rep(#dots - 1)
  return path_utils.resolve(dir, up .. names:gsub("%.", "/")), path_utils.resolve(dir, up)
end

---The new form of the module in `from <module> import ...`, for a relative one
---@param move Neotree.FSRefactor.Move
---@param name string ".", "..pkg.mod"
---@param root string Project
---@return string|nil new_name nil when it stays
---@return boolean|nil lost It leads to the wrong place now, but no name can say so
function M.python_relative_import(move, name, root)
  root = path_utils.normalize(root)
  local named = name:find("[^.]") ~= nil
  local target, base = relative_target(move.was_dir, name)
  if not base or not target then
    return nil
  end

  local new_target = carried_module(move, target, named)
  local now_leads_to = relative_target(move.now_dir, name)
  if now_leads_to == (new_target or target) then
    return nil
  end
  local function is_module(path)
    return path ~= nil and (exists(path .. ".py") or exists(path))
  end
  if not new_target and not is_module(target) and is_module(now_leads_to) then
    return nil -- it is right where it stands now, see script_import()
  end
  target = new_target or target
  base = base == move.old_path and move.directory and move.new_path or carried(move, base) or base

  local package = (not named or is_package(target)) and target or path_utils.parent(target)
  local new_name = dotted_name(move, target, base, package, named, root)
  return new_name, new_name == nil
end

---The new form of an absolute module name that starts at one directory
---@param move Neotree.FSRefactor.Move
---@param name string "pkg.mod"
---@param start string Where the name starts
---@param new_start string Where the new one does
---@param from boolean Whether it stands in `from <name> import ...`
---@return string|nil new_name nil when it stays
---@return boolean|nil lost It leads to the wrong place now, but no name can say so
local function absolute_import_from(move, name, start, new_start, from)
  if not move.directory then
    if name ~= path_utils.path_to_python_module(move.old_path, start) then
      return nil
    end
    local new_name = path_utils.path_to_python_module(move.new_path, new_start)
    return new_name, new_name == nil
  end
  local old_name = names_below(start, move.old_path)
  if not old_name then
    return nil
  end
  if name ~= old_name and not vim.startswith(name, old_name .. ".") then
    return nil
  end

  -- A directory without Python in it is not what is imported: "import json"
  -- has nothing to do with a renamed json/ full of data.
  local rest = name:sub(#old_name + 1)
  if rest ~= "" then
    local path = move.at .. rest:gsub("%.", "/")
    if not exists(path .. ".py") and not exists(path) then
      return nil
    end
  elseif not is_package(move.at) then
    local plain = not from and not name:find(".", 1, true)
    if plain or exists(move.old_path .. ".py") or not holds_modules(move.at) then
      return nil
    end
  end

  local new_name = names_below(new_start, move.new_path)
  return new_name and new_name .. rest, new_name == nil
end

---The directories an absolute name can start at that leads to the renamed path
---@param move Neotree.FSRefactor.Move
---@param name string "pkg.mod"
---@param root string
---@return { [1]: string, [2]: string }[] starts Each before and after the rename
local function name_starts(move, name, root)
  local starts = { { root, root } }
  if move.starts == nil then
    local source, scope = source_root(move.old_path, root)
    local inside = source and scope and rest_below(move.was_dir, scope)
    move.starts = inside and { source, source_root(move.new_path, root) or root } or false
  end
  if move.starts then
    -- The project comes first where both have the name
    local in_root = root .. "/" .. name:gsub("%.", "/")
    if not exists(in_root .. ".py") and not exists(in_root) then
      starts[2] = move.starts
    end
  end
  return starts
end

---The new form of an absolute module name
---@param move Neotree.FSRefactor.Move
---@param name string "pkg.mod"
---@param root string Project
---@param from boolean Whether it stands in `from <name> import ...`
---@return string|nil new_name nil when it stays
---@return boolean|nil lost It leads to the wrong place now, but no name can say so
function M.python_absolute_import(move, name, root, from)
  -- Most imports are of something else: that is settled before the disk is asked
  local own_name = path_utils.filename(module_stem(move.old_path))
  if not ("." .. name .. "."):find("." .. own_name .. ".", 1, true) then
    return nil
  end
  root = path_utils.normalize(root)
  for _, start in ipairs(name_starts(move, name, root)) do
    local new_name, lost = absolute_import_from(move, name, start[1], start[2], from)
    if new_name or lost then
      return new_name, lost
    end
  end
  return nil
end

---Whether a package binds a name to something else than its module of that name:
---after "from .mod import mod" in its __init__.py, "from pkg import mod" is not
---the module.
---@param package string
---@param name string
---@return boolean
local function binds(package, name)
  local file = io.open(package .. "/__init__.py", "rb")
  if not file then
    return false
  end
  local text = "\n" .. (file:read("*a") or ""):gsub("\r", ""):gsub("#[^\n]*", "")
  file:close()
  local whole = name .. "%f[^%w_\128-\255]"
  for _, start in ipairs({ "def%s+", "async%s+def%s+", "class%s+" }) do
    if text:find("\n" .. start .. whole) then
      return true
    end
  end
  if
    text:find("\n" .. whole .. "%s*[:=]") or text:find("%f[%w_]import%s+[%w_.]+%s+as%s+" .. whole)
  then
    return true
  end
  -- The names of a statement in one line, also those between parentheses
  text = text:gsub("(import%s*)(%b())", function(import, names)
    return import .. " " .. names:sub(2, -2):gsub("%s+", " ")
  end)
  for module, names in text:gmatch("%f[%w_]from%s+([%w_%.\128-\255]+)[ \t]+import%f[^%w_]([^\n;]*)") do
    for item in vim.gsplit(names, ",", { plain = true }) do
      local imported, alias = item:match("^%s*([%w_\128-\255]+)%s*(.-)%s*$")
      alias = alias and alias:match("^as%s+(.+)$") or imported
      if alias == name and not (module == "." and imported == name) then
        return true
      end
    end
  end
  return false
end

---Where a name of `from <module> import <name>` is after the rename, when it is
---the renamed module or package itself
---@param move Neotree.FSRefactor.Move
---@param module string ".", "pkg.sub"
---@param name string
---@param root string Project
---@return Neotree.FSRefactor.ImportedModule|nil imported nil when it stays
---@return boolean|nil lost It leads to the wrong place now, but no name can say so
function M.python_imported_module(move, module, name, root)
  local stem = module_stem(move.old_path)
  if name ~= path_utils.filename(stem) then
    return nil
  end
  root = path_utils.normalize(root)
  local package = path_utils.parent(move.old_path)
  local relative = vim.startswith(module, ".")
  local base, new_start
  if relative then
    local target
    target, base = relative_target(move.was_dir, module)
    if target ~= package then
      return nil
    end
  else
    for _, start in ipairs(name_starts(move, module, root)) do
      if start[1] .. "/" .. module:gsub("%.", "/") == package then
        new_start = start[2]
        break
      end
    end
    if not new_start then
      return nil
    end
  end

  local new_target = carried_module(move, package .. "/" .. name, true)
  if not new_target or package .. "/" .. name ~= stem then
    return nil
  end
  local is_data = move.directory and not is_package(move.at) and not holds_modules(move.at)
  local in_module = exists(package .. ".py") and not is_package(package)
  if is_data or in_module or binds(package, name) then
    return nil
  end

  local new_package = path_utils.parent(new_target)
  local new_name = names_below(new_package, new_target)
  if not new_name then
    return nil, true
  end
  if new_package == package then
    return { name = new_name }
  end
  local new_module
  if relative then
    new_module = dotted_name(move, new_package, base, new_package, false, root)
  elseif new_package == new_start then
    new_module = ""
  else
    new_module = names_below(new_start, new_package)
  end
  if not new_module then
    return nil, true
  end
  return { module = new_module, name = new_name }
end

return M
