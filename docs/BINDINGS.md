# Bindings

neotree-fs-refactor.nvim has no global keymaps and no user commands. It works
entirely by subscribing to Neo-tree's own file-operation events — there is
nothing to bind, remap, or wire up with which-key.

## Keymaps

No global ones. In the preview window that asks before references are changed:

| Key                          | Action                                  |
|------------------------------|-----------------------------------------|
| `Y`                          | change the references                   |
| `q`, `n`, `<Esc>`, `<CR>`, `<C-c>` | cancel, all references stay as they are |

## User commands

None. Everything happens automatically on Neo-tree rename/move/delete. For a
manual/programmatic trigger (e.g. from a script, or a different file-tree
plugin's rename event), use the Lua API instead:

```lua
require("neotree-fs-refactor").refactor(old_path, new_path)
```

## Neo-tree event subscriptions

Registered by [`core/event_handlers.lua`](../lua/neotree-fs-refactor/core/event_handlers.lua)
inside `setup()` — nothing to add to your Neo-tree config.

| Neo-tree event | Handler                    |
|-----------------|----------------------------|
| `FILE_RENAMED`   | `core.request.rename` |
| `FILE_MOVED`     | `core.request.rename` |
| `FILE_DELETED`   | `core.request.delete` |

Each is debounced (`debounce_ms`, default 100ms) to collapse rapid repeated
events from the same operation.
