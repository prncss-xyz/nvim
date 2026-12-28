# Toggleterm test analysis — prompts_spec, put_core_spec, create_term_spec

Run: `./scripts/test tests/toggleterm/{prompts_spec,put_core_spec,create_term_spec}.lua`
Result: **5 failing cases across 3 files** (4+8+15 = 27 total cases).
Each fix below was verified against a patched copy in `/tmp/tg_test/` — **all 26 patched cases pass (0 fails)**.

---

## 1. tests/toggleterm/prompts_spec.lua — 3 failures (cases at lines 13, 72, 95)

**Root cause (refactor-caused):** The unstaged refactor deleted
`lua/plugins/toggleterm/prompt_utils.lua` and moved its (byte-identical) content to
`lua/plugins/toggleterm/helpers/prompt.lua` (see git status: `D prompt_utils.lua`, `?? helpers/`).
The specs still `require("plugins.toggleterm.prompt_utils")`, which no longer resolves:
`module 'plugins.toggleterm.prompt_utils' not found`.

**Fix (3 one-line require swaps):**

| Line | Old | New |
|---|---|---|
| 21 | `require("plugins.toggleterm.prompt_utils").with_prompt(...)` | `require("plugins.toggleterm.helpers.prompt").with_prompt(...)` |
| 86 | `require("plugins.toggleterm.prompt_utils").create_task()` | `require("plugins.toggleterm.helpers.prompt").create_task()` |
| 108 | `require("plugins.toggleterm.prompt_utils").create_task()` | `require("plugins.toggleterm.helpers.prompt").create_task()` |

No other changes needed: `with_prompt`, `create_task`, `sender` are verbatim identical between
`prompt_utils.lua` (HEAD) and `helpers/prompt.lua` (working tree). The stubbed
`plugins.toggleterm.config`, `terms.artifact_cwd`, and `harness` modules are unchanged.

## 2. tests/toggleterm/put_core_spec.lua — 1 failure (case "message templates expand the last Neovim message", traceback line 61)

**Root cause (stale expectation, not from the unstaged refactor):** `lua/plugins/toggleterm/put/core.lua`
registers the template variable as `nvim_messages` (line 20: `nvim_messages = function() ... end`),
not `message`. There is no `message` var, so `template()` hits
`assert(vars[key], "unknown template variable: " .. key)` at core.lua:51 → `unknown template variable: message`.
The `{message} → {nvim_messages}` rename was committed before the unstaged refactor (verified in HEAD;
grep shows `{message}` appears only in this test).

**Fix (line 66):**
```lua
-- old
local result = require("plugins.toggleterm.put.core").template("message: {message}")(ctx, {})
-- new
local result = require("plugins.toggleterm.put.core").template("message: {nvim_messages}")(ctx, {})
```
Expected value `"message: last message"` stays unchanged — verified that after the two
`vim.api.nvim_echo(..., true, {})` calls the last `:messages` entry is `"last message"` in headless mode.

## 3. tests/toggleterm/create_term_spec.lua — 1 failure (case "passes only explicitly supported options to toggleterm", assert.same at line 353)

**Root cause (stale expectation, not from the unstaged refactor):** `Term:new` in
`lua/plugins/toggleterm/terms/create_term.lua` no longer passes
`env = { VMUX_COUNT = instance_count }` to `toggleterm.terminal.Terminal:new`.
The `env` block was removed in commit `97617b8` ("ongoing work"; `git log -S VMUX_COUNT`), and
`VMUX_COUNT` is referenced nowhere in `lua/` anymore. The test's expected table still contains
`env = { VMUX_COUNT = 4 }`.
MiniTest `expect.equality(left, right)`: Left = expected (has `env`), Right = actual options (no `env`)
→ mismatch at key `"env"`. The `env` removal is consistent with the test's own intent
("passes only explicitly supported options to toggleterm" — instance_count is deliberately filtered out).

**Fix:** drop the two `env` lines:
- line 339 (result table): remove `env = terminal_options.env,`
- line 357 (expected table): remove `env = { VMUX_COUNT = 4 },`

Keeping `env = terminal_options.env,` in the result table also passes (both sides nil), but removing
both is cleaner since the assertion is about which options are passed through.

---

## Additional finding: clear bug in the refactor (beyond tests — needs a code fix)

| Severity | File:Line | Issue |
|---|---|---|
| **high (runtime error)** | `lua/plugins/toggleterm/init.lua:357` | `require("plugins.toggleterm.prompt_utils").create_task(true)` — module deleted; `mn` "New Task" keymap will error `module 'plugins.toggleterm.prompt_utils' not found` |
| **high (runtime error)** | `lua/plugins/toggleterm/task_panel.lua:236` | `require("plugins.toggleterm.prompt_utils").create_task(false, directory, project_root)` — same dangling reference in the task-panel create-task flow |

The refactor updated `config.lua:3` to `require("plugins.toggleterm.helpers.prompt")` but missed
these two call sites. Both should become `require("plugins.toggleterm.helpers.prompt")`.

---

## Residual risks / out-of-scope observations
- Full-suite run shows unrelated pre-existing failures this task did not cover:
  `task_panel_spec.lua` (8 fails — `vim.fs.relpath` base=nil at `task_panel.lua:15 default_root`),
  `pannel_spec.lua` (3 fails), which also fail on HEAD-independent paths.
- `prompts.lua:49` requires `plugins.toggleterm.terms` (resolves to `terms/init.lua`) — fine.
- No other spec files reference `prompt_utils` or `{message}`.