---@module 'neotree-fs-refactor.@types'

---@class Neotree.FSRefactor.Result
---@field files_changed number Number of files changed
---@field lines_changed number Total lines changed
---@field buffers_updated number Number of buffers updated

---@class Neotree.FSRefactor.Change
---@field row integer Line number, from 1
---@field old string The line as it is, without a CR
---@field new string The line after the rename

---@class Neotree.FSRefactor.Entry
---@field path string File
---@field buffer boolean Whether it was open when the plan was made
---@field changes Neotree.FSRefactor.Change[]

---@class Neotree.FSRefactor.Plan
---@field old_path string
---@field new_path string
---@field entries Neotree.FSRefactor.Entry[] Files that change
---@field candidates integer Files the scan found
---@field impossible boolean The new path has no name to write into a reference

---@class Neotree.FSRefactor.Config
---@field enabled? boolean Whether the plugin is enabled
---@field confirm? boolean Show what would change and ask before changing it (default true; only `false` turns it off)
---@field auto_save? boolean Auto-save buffers after refactoring (not one that had other unsaved changes)
---@field notify_on_refactor? boolean Show notification after refactoring
---@field log_level? Neotree.FSRefactor.LogLevel Least severe message of the file scan that is shown
---@field ignore_patterns? string[] Patterns to ignore (e.g., "node_modules/**")
---@field file_types? table<string, boolean> File types to process (only lua/python/typescript/javascript(react) currently have a pattern replacer)
---@field max_file_size? number Maximum file size in bytes to process
---@field debounce_ms? number Debounce delay for file operations

-- Return empty table (type definitions only)
return {}
