# Code Context — Enabling task: spawn terminal with a provided cwd

Scout results for `nvim/main` (Neovim config, Lua + lazy.nvim; local plugin wrapper namespace `plugins.toggleterm.*`, repo-internal name "neomux").

## Files Retrieved

Terminal-spawning core:

1. `lua/plugins/toggleterm/terms/create_term.lua` (lines 16-40, 60-130) — single place a terminal instance is created. `opts_.dir = opts_.dir or vim.fn.getcwd()` is THE cwd default; `dir` is forwarded into `Terminal:new(opts_)`. Exposes `create_term(opts, send, prepare, min_runtime)` returning `{toggle, focus, is_in_view, send_str, read, restart}`. Also sets `env.VMUX_HASH`, restart/exit policies.
2. `lua/plugins/toggleterm/terms/init.lua` (whole file) — facade: `run`, `focus`, `toggle`, `toggle_panel`, `prepare`, `send_str`, `on_dir`. Contains `make_item` + `normalize_query` (defaults `query.dir = query.dir or { vim.fn.getcwd(), vim.env.HOME }`) and the history/listener model.
3. `lua/plugins/toggleterm/terms/get_commands.lua` (whole file) — resolves config commands for a cwd; sets `v.dir = v.dir or vim.fn.getcwd()`, hash `dir:key:instance_count`; per-cwd `pkg_cache` + `package.add_npm_scripts(commands, cwd)`.
4. `lua/plugins/toggleterm/terms/get_query_fn.lua` (whole file) — query matcher: scalar equality on `item[k]`, list membership, predicate functions; `M.any = function() return true end`. `dir` is a first-class matching key.
5. `lua/plugins/toggleterm/config.lua` (whole file) — `commands` table is the registry of spawnable terminals (what "shell" is: `key="shell"`, no `cmd` → toggleterm default shell, `priority=1`; `"home shell"` has `dir=vim.env.HOME`; `current` returns `{ dir = vim.fn.expand("%:p:h") }`). Also `min_runtime`, `on_status`, `screen_manifests` for the `pi`/`claude` agent terminals.
6. `lua/plugins/toggleterm/init.lua` (whole file) — lazy.nvim plugin spec for toggleterm; keymaps under `domain.pick`/`theme.run`/`ai_insert` parameters, e.g. `oe` → `terms.focus({ key = "shell" })`, `or` → `terms.focus({ key = "home shell" })`.
7. `lua/plugins/toggleterm/terms/ensure_dir.lua` — used before open/spawn to ensure the target dir exists (relevant constraint for arbitrary cwd).
8. `lua/plugins/toggleterm/terms/package.lua` (referenced, not opened) — injects npm scripts into commands for a cwd.

Supporting / integration:

9. `tests/toggleterm/create_term_spec.lua` (lines 1-60) — the established test pattern: MiniTest child Neovim, `package.loaded` stubs for `toggleterm.terminal`, `attach_term`, `window`, `ensure_dir`, then asserts on events. 256+ lines total; also `terms_spec.lua`, `history_spec.lua`, `pannel_spec.lua`, `attach_term_spec.lua`, `screen_status_spec.lua`.
10. `tests/minit.lua` + `scripts/test` — MiniTest harness; run `./scripts/test tests/toggleterm/...`.
11. `.artifacts/terminal-status-panel/spec.md` (whole file) — reference PRD showing issue-tracker/spec conventions and how new terminal features are specified there.
12. `docs/agents/issue-tracker.md` — conventions: `.artifacts/<feature-slug>/spec.md`, issues at `.artifacts/<feature-slug>/issues/NN-<slug>.md`, Status/Answer lifecycle.
13. `.artifacts/index.md`, `.artifacts/neomux.md` — feature backlog; `config.lua` `on_status` appends to `~/neomux.logs`.

## Key Code

cwd is already a first-class dimension everywhere:

```lua
-- create_term.lua
opts_.dir = opts_.dir or vim.fn.getcwd()   -- line 20: default; caller-provided dir wins
local term = Terminal:new(opts_)
```

```lua
-- init.lua (facade)
local function normalize_query(query)
    query = vim.tbl_extend("keep", query or {}, {})
    query.instance_count = ...
    query.dir = query.dir or { vim.fn.getcwd(), vim.env.HOME }
    return query
end
```

```lua
-- config.lua commands registry (samples)
shell       = { priority = 1 },            -- default shell, cwd = current buffer project
["home shell"] = { dir = vim.env.HOME },
current     = function() return { dir = vim.fn.expand("%:p:h") } end,
pi          = { priority=3, cmd="p", tag="agent", screen_manifest=... },
```

```lua
-- get_commands.lua
v.dir = v.dir or vim.fn.getcwd()
v.hash = string.format("%s:%s:%i", v.dir, v.key, v.instance_count)
```

## Architecture

- Keymaps in `lua/plugins/toggleterm/init.lua` call the `terms` facade with a query `{ key = "...", dir = ... }`.
- `terms.focus(query)` → `with_query` → `get_commands(filter)` builds candidate `item` (with `dir`) → `make_item` → `create_term(item, send, ...)` → `Terminal:new{ dir = ... }`.
- Instance identity = hash over `dir:key:instance_count`; history keyed by hash; the status pannel filters the same history via `get_query_fn(query)`.
- So spawning a terminal "with a provided cwd" already flows through: pick/define an item with an explicit `dir` and call `focus`/`run`/`toggle`/`prepare` with a dir-matching query. `ensure_dir` runs on spawn paths.

## Start Here

Open `lua/plugins/toggleterm/terms/create_term.lua` first (the spawn point and cwd forwarder), then `lua/plugins/toggleterm/terms/get_commands.lua` + `config.lua` (where an "enabling" command or function would plug in), then `tests/toggleterm/create_term_spec.lua` for the test harness pattern.

## Constraints / Patterns / Risks

- `dir` must exist (ensure_dir is called before open; rising from a nonexistent dir fails).
- Toggleterm identity: same `dir+key` == same terminal (hash). Spawning with a new cwd creates a new instance unless the same dir/key is reused.
- `pkg_cache` is keyed by cwd — cwd also affects which npm-script commands exist.
- Tests stub `toggleterm.terminal`, `window`, `attach_term`, `ensure_dir` via `package.loaded`; any new public function should be testable the same way.
- Acceptability constraints: no commits unless asked; functional style; `lua/` only outside `/tmp`.
- `.artifacts/<feature-slug>/spec.md` convention should be used for the enabling-task spec/issues.

## Open Questions / User Decisions (needed for implementation confidence)

1. API shape: (a) new entry in `config.commands` with explicit `dir` (e.g. `{ key = "shell@<cwd>" }`), (b) new public function e.g. `M.spawn(dir, opts)` in `terms/init.lua`, or (c) extend existing `run`/`focus` to accept an explicit `dir` override? Recommendation: (b) thin `spawn`/`open_in(dir, opts)` wrapper reusing `create_term`, keeping identity/hash semantics.
2. Does the caller provide a shell command too, or always the default shell with cwd overridden?
3. Should the spawned instance be registered with a `key`/`tag` so it appears in the status pannel/selectors, or be a throwaway "ephemeral" terminal (close_on_exit semantics)?
4. Must non-existent cwd be created (ensure_dir) or rejected?
5. Keymap/entry point: new key under domain+theme, or only API-level for other modules (e.g. the pi agent) to call?
6. Which spec/issue file should host the enabling ticket (`docs/agents/issue-tracker.md` conventions; likely `.artifacts/<slug>/issues/01-<slug>.md`)?