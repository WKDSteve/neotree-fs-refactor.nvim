---@module 'neotree-fs-refactor.core.python_from'
---@brief The `from <module> import <names>` statements of a Python line
---@description
--- Both halves of the statement can name what was renamed: the module, and a
--- name behind `import` that is a module of that package. A name that is still
--- in the same package is renamed where it stands, one that went to another
--- package gets a statement of its own on the same line. The other names stay.

local M = {}

local STATEMENT = "%f[%w_]from%s+()([%w_%.\128-\255]+)()%s+import%f[^%w_]()"
local NAME = "[%w_\128-\255]+"

---@class Neotree.FSRefactor.ImportedModule
---@field module string|nil The package it is in now, "" for none; nil when that did not change
---@field name string Its name there

---@class Neotree.FSRefactor.OpenImport A statement that goes on in the next line
---@field module string As it was before the rename
---@field parentheses boolean Whether it goes on up to a ")", or by a backslash

---An imported name as it is written: "mod", " mod as m"
---@param text string
---@return string|nil space nil when it is something else, "*" for one
---@return string|nil name
---@return string|nil alias " as m" with its spacing, "" without one
local function item_parts(text)
  local space, name, rest = text:match("^(%s*)(" .. NAME .. ")(.*)$")
  if not name or not (rest:match("^%s*$") or rest:match("^%s+as%s+" .. NAME .. "%s*$")) then
    return nil
  end
  return space, name, (rest:gsub("%s+$", ""))
end

---Rewrite the names behind one `import`
---@param names string From behind "import" up to a comment, a ";" or the end of the line
---@param imported fun(name: string): Neotree.FSRefactor.ImportedModule|nil
---@param on_lost fun()
---@param parentheses boolean|nil For a further line of a statement: whether it is in parentheses
---@return string|nil kept The names that stay with the statement, nil when none does
---@return string|nil statement What the name that went elsewhere is imported by now
---@return boolean goes_on Whether the next line belongs to the statement
---@return boolean in_parentheses
local function rewrite_names(names, imported, on_lost, parentheses)
  local open, body, close = names:match("^(%s*%(?%s*)([^)\\\r]*)(.*)$")
  local list, space = body:match("^(.-)([%s,]*)$")
  close = space .. close
  local in_parentheses = parentheses or open:find("(", 1, true) ~= nil
  local goes_on = in_parentheses and not close:find(")", 1, true)
    or not in_parentheses and close:find("\\", 1, true) ~= nil
  -- No name can be taken out: it may be the only one, and what is on the other
  -- lines is not known here
  local cut_off = goes_on or parentheses ~= nil

  local kept, gone, module = {}, {}, nil
  for _, text in ipairs(vim.split(list, ",", { plain = true })) do
    local before, name, alias = item_parts(text)
    local now = name and imported(name)
    if now and now.module and cut_off then
      on_lost()
      now = nil
    end
    if not now then
      kept[#kept + 1] = text
    else
      -- The file goes on using the name it had
      if alias == "" and now.name ~= name then
        alias = " as " .. name
      end
      if now.module then
        gone[#gone + 1] = now.name .. alias
        module = now.module
      else
        kept[#kept + 1] = before .. now.name .. alias
      end
    end
  end

  local statement
  if module then
    local from = module ~= "" and "from " .. module .. " import " or "import "
    statement = from .. table.concat(gone, ", ")
  end
  if #kept == 0 then
    return nil, statement, goes_on, in_parentheses
  end
  kept[1] = kept[1]:gsub("^%s+", "")
  return open .. table.concat(kept, ",") .. close, statement, goes_on, in_parentheses
end

---Rewrite every `from ... import ...` of a line
---@param line string
---@param rename fun(module: string): string|nil The new name of a module, nil when it stays
---@param imported fun(module: string, name: string): Neotree.FSRefactor.ImportedModule|nil Where a name is now that is a module, nil when it stays
---@param on_lost fun() Called for a name that cannot be written any more
---@return string line
---@return boolean found Whether there is such a statement
---@return Neotree.FSRefactor.OpenImport|nil open The last one, when it goes on in the next line
function M.rewrite(line, rename, imported, on_lost)
  local out, pos, open = {}, 1, nil
  while true do
    local start, _, module_at, module, module_end, names_at = line:find(STATEMENT, pos)
    if not start then
      break
    end
    local names = line:match("^[^#;]*", names_at)
    local after = names_at + #names

    local kept, statement, goes_on, parentheses = rewrite_names(names, function(name)
      return imported(module, name)
    end, on_lost)
    open = goes_on and { module = module, parentheses = parentheses } or nil
    -- Spaces before a comment, the CR of a CRLF file
    local tail = names:match("%s*$")

    out[#out + 1] = line:sub(pos, start - 1)
    if kept then
      out[#out + 1] = line:sub(start, module_at - 1)
      out[#out + 1] = rename(module) or module
      out[#out + 1] = line:sub(module_end, names_at - 1)
      out[#out + 1] = statement and kept:gsub("%s+$", "") .. "; " .. statement .. tail or kept
    else
      out[#out + 1] = statement .. tail
    end
    pos = after
  end
  out[#out + 1] = line:sub(pos)
  return table.concat(out), pos > 1, open
end

---Rewrite a further line of a statement
---@param line string
---@param open Neotree.FSRefactor.OpenImport
---@param imported fun(module: string, name: string): Neotree.FSRefactor.ImportedModule|nil See M.rewrite()
---@param on_lost fun()
---@return string line
---@return Neotree.FSRefactor.OpenImport|nil open nil when the statement ends here
function M.rewrite_further(line, open, imported, on_lost)
  local names = line:match("^[^#;]*")
  local kept, _, goes_on = rewrite_names(names, function(name)
    return imported(open.module, name)
  end, on_lost, open.parentheses)
  return kept .. line:sub(#names + 1), goes_on and open or nil
end

return M
