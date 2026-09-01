---@meta
-- Type definitions for luassert used by busted
-- This file is only for LuaLS static analysis

--- A private stand-in, namespaced like the repo's other types: plenary.nvim
--- ships a public `Luassert` class with the same three container fields, and
--- a second declaration of that name is a duplicate rather than an addition.
---@class Neotree.FSRefactor.Luassert
---@field equals fun(expected: any, actual: any, message?: string)
---@field is_true fun(value: any, message?: string)
---@field is_false fun(value: any, message?: string)
---@field is_nil fun(value: any, message?: string)
---@field is_number fun(value: any, message?: string)
---@field is_table fun(value: any, message?: string)
---@field are table
---@field has table
---@field is table
---@field is_not table

---@type Neotree.FSRefactor.Luassert

assert = {}

