# Code Context — my.git & plugins.toggleterm.terms (read-only scout)

## Findings (10 bullets)

1. **Working tree clean** — `git status --short` produced no output (no staged/modified/untracked files).

2. **`lua/my/git.lua`** (~205 lines, module `my.git`). Public API:
   - `M.clone_github()` (no args; drives `vim.ui.input`)
   - `M.create_worktree(branch, on_success)` — `on_success(get_default_file(worktree_path, rel_path))`
   - `M.create_worktree_from_input(cb)` — prompts "Branch name: ", calls `M.create_worktree(branch, cb)`
   - Private: `path_exists(path)`, `relative_path(from, to)`, `get_repo_name(repo_root, branch)`, `get_branch_name(repo_root)`, `link_artifacts(repo_root, repo, branch)`, `get_default_file(repo_dir, preferred_rel)` (LuaDoc `@param repo_dir string`, `@param preferred_rel string|nil`, `@return string`; priority preferred-rel → README.md → first `git ls-files` entry → README.md fallback).

3. **`lua/plugins/toggleterm/terms/init.lua`** (~200 lines, module `plugins.toggleterm.terms`). Public API:
   - `M.run(query)`, `M.focus(query)`, `M.toggle(query)`, `M.toggle_panel(query)`, `M.raise_panel()`, `M.prepare(query)`, `M.send_str(query, str)` (str may be `function(ctx, instance)`), `M.read(hash, opts, cb)` (`opts.len`, `opts.regex`), `M.browse()`, `M.restart(query)`, `M.on_dir()`
   - Internal: `subscribe(listener)` (id-based, returns unsubscribe closure), `notify(...)`, `with_query(query, cb)`, `normalize_query(query)`, `make_item(item, cb)`, `create_and_notify(item, cb)`; module-level `history = create_history("hash")`; `prepare()` doubles as a noop-sentinel (`cb == prepare`).

4. **`my.git` consumers/tests** — `plugin/keymaps.lua:53` `clone_github()`, `:56` `create_worktree_from_input`; `lua/plugins/toggleterm/config.lua:159` `create_worktree(branch, cb)`. Test: `tests/my/git_spec.lua` runs `-u NONE` child, stubs `my.parameters`/`my.create`/`vim.ui.input`/`vim.notify`/`vim.fn.*`/`vim.uv.*`, asserts recorded `mkdir/notify/system/symlink/rename` calls for clone and worktree ops.

5. **`plugins.toggleterm.terms` consumers/tests** — `lua/plugins/toggleterm/init.lua` (focus/toggle/toggle_panel/browse/run/restart), `lua/plugins/toggleterm/put/init.lua` (`send_str`), `lua/plugins/toggleterm/repl.lua`, `plugin/rooter.lua:97` (`on_dir()`), `lua/my/ui_toggle.lua:28` (`raise_panel()`). Tests in `tests/toggleterm/`: `terms_spec.lua` (focus + status pub/sub via `package.loaded` stubs), `create_term_spec.lua`, `pannel_spec.lua`, `history_spec.lua`, `screen_status_spec.lua`.

6. **Risk (medium):** `lua/my/diff.lua:30` calls `require("plugins.toggleterm.terms").focus_term({ key = "diff" })` but init.lua exports only `focus` — nil call if that path executes. **Open question (low):** `terms_spec.lua` ("notify only for unseen status transitions") passes `event.seen` on status events, but init.lua's subscriber only checks `event.type == "status" and event.value ~= item.status`; the `seen` filter must live upstream (`screen_status.lua`/`attach_term.lua`).

7. **Decision (my.git):** synchronous shelling via `vim.fn.system` (table form) gated on `vim.v.shell_error`; uses the `gh` CLI for `repo view`/`repo clone`/`repo create --public --clone` instead of git https — deliberate CLI-first flow.

8. **Decision (my.git):** artifact linkage — symlink `<repo>/.artifacts` → relative path to central `artifacts/<repo>/<branch>` (branch "/" → "-") via `relative_path`; `get_repo_name` disambiguates when branch dir basename == repo name; skips existing links (idempotent), WARN-notify on mkdir/symlink failure, never blocks.

9. **Decision (terms/init.lua):** pub/sub with module-level `history = create_history("hash")` singleton; events `create|focus|status|url|detach` drive history insert, status sync via `config.on_status(item)`, url attach (`item.term.url`), and purge on detach; `subscribe` returns id-keyed unsubscribe closure used by panel/lifecycle.

10. **Decision (terms/init.lua):** query pipeline — `normalize_query` injects `vim.v.count` into `instance_count`, defaults `dir` to `{ vim.fn.getcwd(), vim.env.HOME }`; `with_query` resolves history hit → else best command via `utils.max_of(get_commands(filter), gt_item)` (comparator `compose_gt(priority>0, lt instance_count, gt key, gt dir)`); prompt mode uses `vim.ui.select` with `format_item` variant toggled on `query.dir == any` / HOME. `M.run` sorts choices by `format_item(false)` string compare.

## Start Here
`lua/plugins/toggleterm/terms/init.lua` (its pub/sub + `with_query` pipeline are the core; `tests/toggleterm/terms_spec.lua` shows the stub contract) — then `lua/my/git.lua` against `tests/my/git_spec.lua` for branch/worktree behavior changes.