# Configuration

Everything is passed to `require("neotree-fs-refactor").setup({ ... })`; every
field is optional. The defaults live in
[`config/DEFAULTS.lua`](../lua/neotree-fs-refactor/config/DEFAULTS.lua).

Your table is merged into the defaults: in `file_types` only the keys you name
change, while a list you give for `ignore_patterns` replaces the default list.

```lua
require("neotree-fs-refactor").setup({
  confirm = true,
  auto_save = false,
  file_types = { python = false }, -- the other filetypes stay enabled
})
```

## Options

| Option | Type | Default | Effect |
| --- | --- | --- | --- |
| `enabled` | boolean | `true` | `false`: `setup()` does not subscribe to Neo-tree's events, and takes back what an earlier `setup()` subscribed (pending events and an open preview are cancelled). A direct call of `refactor()` does nothing but warn. |
| `confirm` | boolean | `true` | Show every change in a preview and ask before anything is rewritten. Without a UI nothing is changed. Only `false` turns it off: references are then rewritten without asking. |
| `auto_save` | boolean | `false` | Save an open buffer after its references were rewritten. A buffer that had unsaved changes, or whose text differs from the file on disk, is not saved, and a warning says so. Files that are not open are written to disk in either case. |
| `notify_on_refactor` | boolean | `true` | Show the summary after a rename, move or delete. Warnings (files that could not be updated, references to a deleted file, a cancelled preview) are shown in either case. The two progress messages of `confirm = false` ("Refactoring: ...", "Found N files ...") follow this option too. |
| `log_level` | string | `"info"` | The least severe message of the file scan that is shown: `"debug"`, `"info"`, `"warn"` or `"error"`. |
| `ignore_patterns` | string[] | see below | Files and open buffers below the project root that are left alone. See [Ignore patterns](#ignore-patterns). |
| `file_types.lua` | boolean | `true` | Rewrite `require()` in Lua files and buffers. |
| `file_types.typescript` | boolean | `true` | Rewrite relative import paths in `typescript` files and buffers. |
| `file_types.javascript` | boolean | `true` | Rewrite relative import paths in `javascript` files and buffers. |
| `file_types.typescriptreact` | boolean | `true` | The same for `typescriptreact` (`.tsx`). |
| `file_types.javascriptreact` | boolean | `true` | The same for `javascriptreact` (`.jsx`). |
| `file_types.python` | boolean | `true` | Rewrite `from`/`import` in Python files and buffers. |
| `max_file_size` | number | `1048576` (1 MiB) | Size in bytes above which the project scan skips a file. It does not apply to buffers that are already open. Must be greater than 0. |
| `debounce_ms` | number | `100` | Delay in milliseconds before a Neo-tree event is processed; a repeated event for the same paths restarts it. Does not affect `refactor()`. Must be 0 or greater. |

`file_types` is keyed by Neovim filetype. Adding another filetype has no effect:
only the ones above have a pattern replacer.

`setup()` checks `file_types` (a table), `max_file_size` and `debounce_ms`. If
one is invalid it reports an error and subscribes to nothing.

## Ignore patterns

The default:

```lua
ignore_patterns = {
  "node_modules/**",
  ".git/**",
  "dist/**",
  "build/**",
  "*.min.js",
}
```

The patterns are globs, read much like lines of a `.gitignore`:

- a pattern without a slash matches a name at any depth;
- a pattern with a slash starts at the project root (the working directory);
- what lies below a matching directory is ignored too.

Independent of this option, `.git` and `node_modules` at any depth, and `dist`
and `build` directly in the project root, are always skipped. Giving an empty
list does not change that.

## See also

- [Usage and API](../README.md#usage)
- `:checkhealth neotree-fs-refactor` reports whether the plugin is enabled,
  `auto_save` and `max_file_size`.
