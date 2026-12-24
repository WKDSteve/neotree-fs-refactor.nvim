-- .testing.lua -- configuration of testing.nvim for this project (its docs/CONFIG.md lists every key).
-- Loading this file executes it (same trust as running the specs).
return {
  -- Lua module root of the project.
  plugin = "neotree-fs-refactor",
  -- The specs live in tests/ (lower case) and also run on plenary.nvim (tests/run_tests.sh). A TESTS/
  -- next to it would be the same directory on a case-insensitive file system.
  roots = { "tests" },
  minit = "tests/minimal_init.lua",
  dialect = "busted",
  -- None: neo-tree is a double in the specs (lib.nvim in scripts/test.sh is for the runner).
  deps = {},
  -- One nvim per spec file: the specs change the working directory and replace vim.notify.
  isolated = "file",
  guards = {
    fs = "error",
    scheduled_error = "error",
    prompt = "error",
    deprecation = "error",
    process_net = "error",
  },
  guard_allow = {
    -- integration_spec.lua: its fixture directory (on Windows below %TEMP%, which is allowed anyway).
    fs = { "/tmp/test_neotree_fs_refactor_integration" },
    -- The project scan runs ripgrep;
    -- preview_spec.lua: an editor with a UI, for real keys (-u NONE, XDG directories of its own).
    spawn = { "rg", "nvim" },
  },
}
