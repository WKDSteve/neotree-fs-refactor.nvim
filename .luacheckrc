-- luacheck configuration for neotree-fs-refactor.nvim
std = "luajit"
-- `vim` is writable (we set vim.g.*, vim.bo[buf].* etc.); `read_globals` would
-- flag those field assignments as "setting a read-only field".
globals = { "vim" }
max_line_length = false
files["TESTS/"] = { std = "+busted" }
-- A stand-in for LuaLS that declares luassert's `assert`.
exclude_files = { "TESTS/@types.lua" }
