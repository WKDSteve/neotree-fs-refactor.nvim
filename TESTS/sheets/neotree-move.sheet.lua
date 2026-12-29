-- Live check with the real neo-tree: a TypeScript file, a folder and a file with unsaved text are moved with `m`, the
-- new place typed, in a project in a temp folder.
-- Where neo-tree.nvim, nui.nvim and plenary.nvim come from: TESTS/neotree.lua; without them the sheet is a reported skip.

-- Neo-tree on `path`, `m`, and `dest` typed over the path it offers. The cursor is neo-tree's: it moves it a moment after
-- the tree is there, and `m` must not come before that.
local function move(path, dest)
  return {
    {
      -- not `:Neotree reveal_file=`, which refuses a folder
      lua = ([[require("neo-tree.command").execute({ reveal_file = _G.root .. "/%s" })]]):format(
        path
      ),
      note = "the tree, on " .. path,
    },
    { wait = ([[_G.at("%s")]]):format(path), timeout = 15000 },
    { keys = "m" },
    {
      wait = ([[_G.offers("%s")]]):format(path),
      timeout = 5000,
      note = "neo-tree asks for the new place",
    },
    { input = "<End><C-u>" .. dest .. "<CR>" },
  }
end

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/neotree.lua").setup({
      ["src/page.ts"] = 'import { y } from "./y"\nimport { z } from "../z"\n',
      ["src/draft.ts"] = 'import { y } from "./y"\n',
      ["src/y.ts"] = "export const y = 1\n",
      ["z.ts"] = "export const z = 1\n",
      ["src/widgets/a.ts"] = 'import { b } from "./deep/b"\nimport { y } from "../y"\n',
      ["src/widgets/deep/b.ts"] = 'import { a } from "../a"\n',
      ["src/main.ts"] = 'import "./page"\nimport "./widgets/a"\nimport "./widgets/deep/b"\n',
    })]],
    note = "a project of seven files; neo-tree and the plugin set up",
  },
}

local function add(more)
  for i = 1, #more do -- a sheet loads without ipairs and vim
    steps[#steps + 1] = more[i]
  end
end

-- a file
add(move("src/page.ts", "lib/ui/page.ts"))
add({
  {
    wait = [[_G.asks('+ import { y } from "../../src/y"') and _G.asks('+ import { z } from "../../z"')
      and _G.asks('+ import "../lib/ui/page"')]],
    timeout = 5000,
    note = "the preview shows the imports of the moved file and the one of it",
  },
  {
    expect = [[_G.text("src/page.ts") == nil and _G.has("lib/ui/page.ts", '"./y"') and _G.has("src/main.ts", '"./page"')]],
    note = "moved, no import changed yet",
  },
  { keys = "Y" },
  {
    wait = [[_G.text("lib/ui/page.ts") == 'import { y } from "../../src/y"\nimport { z } from "../../z"\n'
      and _G.has("src/main.ts", 'import "../lib/ui/page"\n')]],
    timeout = 5000,
    note = "Y changes them",
  },
})

-- a folder
add(move("src/widgets", "lib/widgets"))
add({
  {
    wait = [[_G.asks('+ import "../lib/widgets/a"') and _G.asks('+ import "../lib/widgets/deep/b"')
      and _G.asks('+ import { y } from "../../src/y"')]],
    timeout = 5000,
    note = "the preview shows the imports of files below the folder, and the one that leads out of it",
  },
  {
    expect = [[not _G.asks("./deep/b\"\n") and not _G.asks('"../a"')]],
    note = "the imports between the files of the folder are not in it",
  },
  { keys = "Y" },
  {
    wait = [[_G.text("src/main.ts") == 'import "../lib/ui/page"\nimport "../lib/widgets/a"\nimport "../lib/widgets/deep/b"\n'
      and _G.text("lib/widgets/a.ts") == 'import { b } from "./deep/b"\nimport { y } from "../../src/y"\n']],
    timeout = 5000,
    note = "Y changes them",
  },
  {
    expect = [[_G.text("lib/widgets/deep/b.ts") == 'import { a } from "../a"\n' and _G.text("src/widgets/a.ts") == nil]],
    note = "the import between the moved files stays",
  },
})

-- a file with unsaved text
add({
  {
    lua = [[vim.cmd("wincmd l | edit " .. vim.fn.fnameescape(_G.root .. "/src/draft.ts"))
      vim.api.nvim_buf_set_lines(0, 0, 0, false, { "// unsaved" })]],
    note = "a buffer with unsaved text",
  },
})
add(move("src/draft.ts", "lib/ui/draft.ts"))
add({
  {
    wait = [[_G.asks("y/n:")]],
    timeout = 5000,
    note = "neo-tree asks whether to save it under the new name; the preview waits",
  },
  { input = "n<CR>" },
  {
    wait = [[_G.asks('+ import { y } from "../../src/y"') and _G.asks("(open buffer)")]],
    timeout = 5000,
    note = "answered: now the preview, with the import in the buffer",
  },
  { keys = "Y" },
  {
    wait = [[(function()
      local buf = vim.fn.bufnr(_G.root .. "/lib/ui/draft.ts")
      return buf > 0 and vim.bo[buf].modified and _G.F.text(buf) == '// unsaved\nimport { y } from "../../src/y"'
    end)()]],
    timeout = 5000,
    note = "Y changes the import in the buffer, which keeps its unsaved text",
  },
  {
    expect = [[_G.text("lib/ui/draft.ts") == 'import { y } from "./y"\n' and _G.text("src/draft.ts") == nil
      and vim.v.errmsg == "" and not _G.heard("failed")]],
    note = "nothing was saved behind the user's back; no error",
  },
  {
    lua = [[vim.cmd("Neotree close"); vim.fn.chdir(vim.fs.dirname(_G.root))]],
    note = "out of the project",
  },
})

return {
  id = "neotree-fs-refactor.move",
  title = "neotree-fs-refactor: m in the real neo-tree leads to the preview, and the imports follow",
  feature = "neotree-fs-refactor.rename-delete",
  engine = "rpc",
  minit = "TESTS/minimal_init.lua",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/neotree.lua").find() ~= nil]],
      reason = "neo-tree.nvim, nui.nvim or plenary.nvim is not installed here",
    },
  },
  steps = steps,
}
