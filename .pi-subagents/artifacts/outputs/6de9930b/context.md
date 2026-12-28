# Code Context — `terms.spawn` enabling task (verified findings)

Contract decided by supervisor: `terms.spawn` takes an options table with **required `cmd`** and **required `dir`**; **always fresh** (never reuses an existing terminal for the same cwd); **rejects missing/invalid cwd**; **tracked normally** (history + status panel); consumed by a future `my.git.lua` worktree+Pi launcher.

## Files inspected (all verified by direct read)

1. `lua/plugins/toggleterm/terms/init.lua` (whole file) — facade. All public API flows through `with_query(query, cb)`: `normalize_query` defaults `query.dir = query.dir or { vim.fn.getcwd(), vim.env.HOME }` (note: table of matching dirs). Resolution order: `history.find(filter)` → reuse instance; else `get_commands(filter)` → `make_item(item, cb)` → `create_and_notify`.
2. `lua/plugins/toggleterm/terms/get_commands.lua` (whole file) — `get_commands(filter)` deep-copies `config.commands`, resolves function values, sets per-item defaults: `key`, `display_name`, `tag`, `idle_timeout`, `instance_count = vim.v.count1`, `v.dir = v.dir or vim.fn.getcwd()`, and `v.hash = get_hash(v)` where `get_hash(o) = string.format("%s:%s:%i", o.dir, o.key, o.instance_count)`. `pkg_cache` is keyed by cwd (npm scripts). Filter is applied inside `get_commands`.
3. `lua/plugins/toggleterm/terms/create_term.lua` (whole file) — low-level constructor `M.create_term(opts, send, prepare, min_runtime)`:
   - `opts_ = vim.deepcopy(opts)`; `opts_.dir = opts_.dir or vim.fn.getcwd()`; sets `env.VMUX_HASH`, `on_open`, `on_create`, `on_exit` (status events + restart policy); `close_on_exit` derived from `on_exit` ("keep"/"restart" → false, else true).
   - `Terminal:new(opts_)`; **spawns only when `prepare` (the `prepare()` noop flag) is truthy** — otherwise not opened until returned `focus()`/`toggle()` is called.
   - Returns handle `{ toggle, focus, is_in_view, send_str, read, restart }`. `focus()` → `hide_last()`, `ensure_dir(opts_.dir)`, `term:toggle()`, sets `last_terminal`.
   - **Does NOT register history and does NOT open/focus by itself.** Event notification is passed to caller-provided `send`; history registration happens in `init.lua`.
4. `lua/plugins/toggleterm/terms/ensure_dir.lua` (whole file) — **misleading name; it is NOT a mkdir helper.** It ensures a regular file window shows a project file inside the dir (opens remembered `window.get_path(dir)` path, else `README.md` or first `git ls-files` entry, in the last file window). No directory creation anywhere in the spawn path today. (Minor oddity: `if not dir then` reads a truthy dir, so the README fallback effectively only runs via the `window.get_path` path when that returns nil; `if not path or path == "" then return end` guards the rest.)
5. `lua/plugins/toggleterm/terms/history.lua` (whole file) — `create_history("hash")`: `insert` dedupes by `item.hash` (moves to end); `find`/`filter` iterate newest-first; `purge(id)`.
6. `lua/plugins/toggleterm/terms/utils.lua` (whole file) — `max_of`, `all_of`, `compose_gt`, `gt_field`, `lt_field`.
7. `lua/plugins/toggleterm/terms/window.lua` (whole file) — `get_ctx`, `get_path(dir)` (remembered path or nil), `create` (delegates `my.create`), `is_visible`, `is_in_view`.
8. `lua/plugins/toggleterm/terms/panel.lua` (whole file) — renders `history.filter(get_query_fn(query))`; selection calls `item.term.focus()`. "Tracked normally" = history insert → visible in panel/selectors automatically.
9. `lua/plugins/toggleterm/config.lua` (whole file) — commands registry; existing `implement` command already calls `my.git.create_worktree(branch)` then runs `p <prompt>` (close relative of the future feature, shows the pattern). `min_runtime = 10000`; `on_status` appends to `~/neomux.logs`.
10. `tests/toggleterm/create_term_spec.lua` (whole file) — pattern: `child.restart({"-u","NONE"})`, stub `package.loaded["toggleterm.terminal"]`, `attach_term`, `window`, `ensure_dir`, set `package.path` to repo `lua/?.lua`, require, assert on captured events/options.
11. `tests/toggleterm/terms_spec.lua` (whole file) — pattern for facade-level tests: stub `history`, `create_term`, `config`, `get_query_fn`, `utils`, `get_commands`, `format_item`; drive `require("plugins.toggleterm.terms").focus(...)`; assert events/notifications.
12. `docs/agents/issue-tracker.md` (whole file) — conventions below.

## Key design facts for `spawn`

- **History registration path:** `init.lua`'s module-level `subscribe` listener inserts into `history` on `{type="create"}`/`{type="focus"}` events. `create_and_notify` = `create_term(...)` + `notify({type="create"})` + `cb(item)`. So tracking happens iff spawn routes through this notify path (or `history.insert` directly).
- **Freshness/uniqueness:** identity = hash `dir:key:instance_count`. `history.insert` REPLACES an entry with the same hash. So "always fresh" demands a **unique key per spawn** (e.g. `key = "spawn:" .. <monotonic counter>`), not just a unique dir — same dir + same key + same count would dedupe/replace, and `history.find` would return the existing instance.
- **No validation exists today:** `get_commands` defaults dir to cwd; `create_term` forwards dir to toggleterm; nonexistent dir fails asynchronously at toggleterm jobstart with no eager check. `spawn` must add eager validation (e.g. `vim.fn.isdirectory(dir) == 1`; consider `vim.fn.expand`/normalize and absolute-path handling).
- **No auto-open today:** `M.focus` calls `instance.term.focus()` after creation; plain `create_term` with `prepare` falsy only spawns when focused/toggled. spawn's open/focus behavior is a remaining decision.
- **Return values today:** all `M.*` public functions return nothing (`M.run`, `M.focus`, `M.toggle`, `M.prepare`, `M.send_str` return nil); `M.read` returns the read result. `make_item`/`create_and_notify` pass `cb(item)`.

## Smallest consistent design (recommendation)

1. Add `M.spawn(opts)` in `init.lua`: validate `opts.dir` eagerly (`error` or notify on invalid), build item `{ cmd = opts.cmd, dir = <normalized>, key = "spawn:" .. next_id, tag = "spawn", instance_count = 1, hash = get_hash-equivalent }` and route through the existing `make_item`/`create_and_notify` path (function `cmd` support comes free). Use a monotonic counter (module-local) for uniqueness to satisfy always-fresh.
2. Optionally re-export/verify `get_commands.get_hash` or inline the hash format `string.format("%s:%s:%i", dir, key, instance_count)`.
3. Tests: new `tests/toggleterm/spawn_spec.lua` following `terms_spec.lua` stub pattern; e.g. (a) spawn creates + notifies → history insert; (b) spawn with nonexistent dir errors (real `isdirectory` on a fake path under `/tmp`); (c) two spawns same dir → distinct hashes, both in history; (d) opened/focused if that decision lands.
4. Planning artifact per `docs/agents/issue-tracker.md`: `.artifacts/<feature-slug>/spec.md` + `.artifacts/<feature-slug>/issues/01-<slug>.md` (Status line, `## Comments`, `## Answer`); suggested slug `terminal-spawn-cwd`. Existing slugs use kebab-case (e.g. `terminal-status-panel`). Backlog files: `.artifacts/neomux.md`, `.artifacts/index.md`.

## Remaining product decisions

1. **Open/focus behavior:** should `spawn` immediately open+focus the terminal (like `M.focus`), or start it hidden and return a handle for the caller (future `my.git.lua`) to focus? Consumer (worktree + Pi `/implement @file`) suggests open+focus.
2. **Return value:** return the `instance` handle (deviates from nil-returning siblings) vs return nil for consistency.
3. **Error convention on invalid dir:** hard `error(...)` vs `vim.notify(...)` + return nil.
4. **dir normalization scope:** expand `~` / require absolute / resolve symlinks? Exact validation predicate (e.g. also require readable dir).
5. **on_exit policy for spawned terminals:** default "close" (current default when `on_exit` nil) vs "keep"/"restart".
6. **Feature slug/artifact naming** for the planning ticket (suggest `terminal-spawn-cwd`).

## Risks

- `ensure_dir` is a file-window helper, not mkdir — do not assume it protects spawn.
- Default shell (`{ priority = 1 }`, no cmd) exists; spawn with an explicit cmd follows a different (already supported) branch in `make_item`.
- History dedupe by hash means freshness requires unique key — easy to get wrong if reusing a fixed `key = "spawn"`.
- `min_runtime`/restart policy applies to the spawned terminal via `create_term`'s `on_exit` handling; a long-running Pi session with default "close" policy will close on exit (likely desired for a one-shot launcher).