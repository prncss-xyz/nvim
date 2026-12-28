Finalizing now with verified findings.

# Verified Findings — `terms.spawn` enabling task

**Contract (from supervisor):** `terms.spawn(options)` with **required `cmd` + `dir`**; **always fresh**; **reject missing/invalid cwd**; **tracked normally**; consumer = future `my.git.lua` worktree+Pi launcher.

## Architecture facts (verified by direct read)

- **`init.lua`** (`lua/plugins/toggleterm/terms/init.lua`): all public API goes through `with_query` → `history.find` (reuse) else `get_commands` → `make_item` → `create_and_notify`. History registration happens ONLY via the module-level `subscribe` listener on `{type="create"}`/`{type="focus"}` events (`create_and_notify` calls `create_term` then `notify({type="create"})`). `normalize_query` defaults `query.dir = query.dir or { vim.fn.getcwd(), vim.env.HOME }`.
- **`get_commands.lua`**: item defaults set here; **hash = `string.format("%s:%s:%i", dir, key, instance_count)`**; `v.dir = v.dir or vim.fn.getcwd()`; `instance_count = vim.v.count1`. `pkg_cache` keyed by cwd.
- **`create_term.lua`**: `opts_.dir = opts_.dir or vim.fn.getcwd()`; `Terminal:new(opts_)`; spawns immediately **only when `prepare` flag truthy** (otherwise lazy until `focus()`/`toggle()`); returns `{toggle, focus, is_in_view, send_str, read, restart}`. **It does NOT register history and does NOT open/focus by itself.** No dir validation anywhere.
- **`ensure_dir.lua`** — **misleading name; it is NOT a mkdir utility.** It opens a project file (README/git-ls-files/remembered path) in the file window. No directory creation exists in the spawn path today. **Precise invalid-dir behavior today: none — a nonexistent dir fails asynchronously at toggleterm jobstart.**
- **`history.lua`**: `insert` **replaces** entries with the same hash. Therefore "always fresh" requires a **unique `key` per spawn** (e.g. `"spawn:" .. counter`) — reusing key+dir would dedupe/replace and `history.find` would reuse the existing instance.
- **`panel.lua`** renders `history.filter(...)` → "tracked normally" comes for free once create-notify inserts into history.

## Recommended minimal design

1. `M.spawn(opts)` in `init.lua`: eagerly validate `opts.dir` (`vim.fn.isdirectory`); build item `{cmd, dir, key = "spawn:"..counter, tag = "spawn", instance_count = 1, hash = ...}`; route through existing `make_item`/`create_and_notify` (function `cmd` support is free).
2. Tests: new `tests/toggleterm/spawn_spec.lua` following `terms_spec.lua` stub pattern (.artifacts-style cases: creates+notifies→history; invalid dir errors; two spawns same dir → distinct hashes; open/focus if decided).
3. Planning artifact per `docs/agents/issue-tracker.md`: `.artifacts/<slug>/spec.md` + `.artifacts/<slug>/issues/01-<slug>.md`; suggested slug `terminal-spawn-cwd`.

## Remaining product decisions

1. Open+focus immediately vs start hidden and return handle (consumer `my.git.lua` suggests open+focus).
2. Return value: instance handle vs nil (siblings return nil).
3. Invalid-dir handling: `error(...)` vs `vim.notify` + nil.
4. dir normalization scope (expand `~`, absolute, readable?).
5. `on_exit` policy for spawned terminals (default "close" when nil).
6. Feature slug/artifact naming confirm.

Findings were written to the authoritative path `.pi-subagents/artifacts/outputs/6de9930b/context.md` (8546 bytes).