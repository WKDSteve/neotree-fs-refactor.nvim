```
┌──────────────────────────────────────────────────────────────────────────┐
│                      neotree-fs-refactor.nvim                            │
└──────────────────────────────────────────────────────────────────────────┘
```

![Neovim](https://img.shields.io/badge/Neovim-0.10%2B-brightgreen?logo=neovim&logoColor=white)
![Lua](https://img.shields.io/badge/Lua-5.1%2FLuaJIT-blue?logo=lua)
![Status](https://img.shields.io/badge/status-unmaintained-lightgrey)

> [!IMPORTANT]
> **This plugin is no longer developed. Its successor is
> [filetree.nvim](https://github.com/WKDSteve/filetree.nvim)**, which updates
> references itself when you rename, move or delete a file, with its own tree
> or on top of Neo-tree and others (see
> [References](https://github.com/WKDSteve/filetree.nvim/blob/main/docs/FEATURES/FILEOPS.md#references)).
>
> When you switch: TypeScript/JavaScript is off there by default
> (`refs = { providers = { ts_js = true } }`). As of December 2026 it does not
> yet rewrite the relative imports *inside* a moved TS/JS or Python file, nor
> `from . import mod` when `mod` itself is renamed.

Automatic `require()`/`import` reference updates for Neo-tree file operations.
Rename or move a file/directory in Neo-tree, and every reference to it
elsewhere in your project — plus any open buffer — gets rewritten to match,
once you have seen the changes and confirmed them.

## Features

- **Automatic on rename/move**: subscribes to Neo-tree's own events, nothing
  to wire up in your Neo-tree config.
- **Lua, Python, TypeScript, JavaScript**: `require()`, `from`/`import`, and
  relative TS/JS imports (computed correctly per referencing file, not a
  single global guess).
- **Directory renames cascade**: renaming `testfs/rem` → `testfs/remolus`
  also updates `require("testfs.rem.da")` → `require("testfs.remolus.da")`,
  and in the same way `from "./rem/da"` in TS/JS and `from testfs.rem.da
  import x` or `from .rem.da import x` in Python.
- **A moved file keeps its own imports working**: its relative TS/JS and
  Python imports are rewritten to lead to the same files from the new place.
  Between the files of a moved directory they stay as they are.
- **No hard external dependency**: uses ripgrep when it's on `$PATH` for a
  fast project scan, and falls back to a pure-Lua directory walk otherwise.
- **Delete warnings**: notifies you when a deleted file still has references
  elsewhere, instead of silently leaving them broken.

## Requirements

- Neovim >= 0.10 (uses `vim.system()`)
- [neo-tree.nvim](https://github.com/nvim-neo-tree/neo-tree.nvim)
- ripgrep (optional — a pure-Lua fallback is used automatically without it)

## Installation

### lazy.nvim

```lua
{
  "StefanBartl/neotree-fs-refactor.nvim",
  dependencies = { "nvim-neo-tree/neo-tree.nvim" },
  event = "VeryLazy",
  config = function()
    require("neotree-fs-refactor").setup()
  end,
}
```

### packer.nvim

```lua
use {
  "StefanBartl/neotree-fs-refactor.nvim",
  requires = { "nvim-neo-tree/neo-tree.nvim" },
  event = "VeryLazy",
  config = function()
    require("neotree-fs-refactor").setup()
  end,
}
```

## Configuration

`setup({})` accepts a `Neotree.FSRefactor.Config` table (see
[`@types.lua`](lua/neotree-fs-refactor/@types.lua)). Every field is optional;
shown here with its default (what each option does:
[`docs/configuration.md`](docs/configuration.md)):

```lua
require("neotree-fs-refactor").setup({
  enabled = true,
  confirm = true,              -- show the changes and ask first; false: change without asking
  auto_save = false,           -- save buffers after rewriting a reference in them
                               -- (not one that had other unsaved changes)
  notify_on_refactor = true,   -- show a summary notification per rename
  log_level = "info",          -- "debug" also names what the file scan does
  ignore_patterns = {
    "node_modules/**", ".git/**", "dist/**", "build/**", "*.min.js",
  },
  file_types = {                -- only filetypes with a pattern replacer
    lua = true,
    typescript = true,
    javascript = true,
    typescriptreact = true,
    javascriptreact = true,
    python = true,
  },
  max_file_size = 1024 * 1024, -- skip files larger than this (bytes)
  debounce_ms = 100,            -- debounce rapid rename/move/delete events
})
```

## Usage

Rename or move a file/directory in Neo-tree. The plugin:

1. Looks for references to the old path in the open buffers and in the
   project (ripgrep if available, otherwise a plain directory walk).
2. Shows every file and line that would change, old and new, in a floating
   window. `Y` changes them. `q`, `n`, `<Esc>`, `<CR>` or closing the window
   cancels: the references stay as they are, and a message says so.
3. Rewrites the matching `require()`/`import` statements. A line that was
   changed since the preview is not overwritten: its file is left out and named.

The file itself is renamed by Neo-tree before the question; cancelling does not
undo that. Several renames in a row are asked about one after the other, and the
question waits while Neo-tree asks one of its own (a moved file with unsaved
changes). Without a UI (`nvim --headless`) nothing is changed unless
`confirm = false`.

Deleting a file instead prints a warning listing any file that still
references it, so you know what to go fix.

### Programmatic API

```lua
-- Manually trigger the same reference update Neo-tree triggers automatically
-- (useful for scripting, or wiring up a different file-tree plugin's rename event).
-- It asks first, too, unless confirm = false.
require("neotree-fs-refactor").refactor(old_path, new_path)

-- Same checks as :checkhealth neotree-fs-refactor
require("neotree-fs-refactor").check()
```

## Known limitations

- Only `require()`/`import` statements are rewritten — a later reference to
  the same module via a bound local name (e.g. Python's
  `pkg.util.shared.greet()` after `import pkg.util.shared`) is not.
- Python: a renamed module keeps its old name in the file:
  `from . import mod` becomes `from . import new as mod`. When it moves to
  another package beside other names, it gets a statement of its own on the same
  line (`from . import a; from .sub import mod`). A list over several lines
  cannot be split like that: it stays, with a warning.
- Python: absolute names start at the working directory, or at the innermost
  `src/` or directory with a `pyproject.toml` or `setup.py` around the renamed
  file. The latter only counts for files of the same project.
- Python: when no package holds both files after a move, a relative import
  becomes an absolute one. Its name starts at the outermost directory with an
  `__init__.py`, or as above when there is none. An import that
  no name can express any more (`my-dir/`) stays, with a warning.
- TS/JS: path aliases (`@/x`) and paths outside of `import`, `export … from`
  and `require()` (`jest.mock("./x")`, `new URL("./x", …)`) are not rewritten.
- No AST/treesitter parsing — matching is pattern-based, so requires/imports
  split across multiple lines or built from string concatenation aren't
  recognized. The names of a Python `from … import (…)` list are.

See [`docs/ROADMAP.md`](docs/ROADMAP.md) for what's planned to address these.

## Testing

```bash
TESTS/run_tests.sh
```

Requires [plenary.nvim](https://github.com/nvim-lua/plenary.nvim) (installed
automatically by the script if missing). Covers path utilities and an
end-to-end integration suite (Lua/Python/TS/JS rename scenarios, including a
negative control for similarly-named-but-unrelated modules).

## Health check

```vim
:checkhealth neotree-fs-refactor
```

## Documentation

- [`:help neotree-fs-refactor`](doc/neotree-fs-refactor.txt)
- [`docs/configuration.md`](docs/configuration.md) — every option, its default and effect
- [`docs/BINDINGS.md`](docs/BINDINGS.md) — keymaps/commands/events (there are
  none to bind; this plugin is purely event-driven)
- [`docs/ROADMAP.md`](docs/ROADMAP.md) — planned features and known gaps
- [`docs/PROJECT-STRUCTURE.md`](docs/PROJECT-STRUCTURE.md) — module layout and data flow
