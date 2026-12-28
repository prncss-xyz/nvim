# Code Context: implement-spec-worktree feature

## Task (from user)

In `lua/my/git.lua`, add a function that, when called while the current file path
matches `.artifacts/<branch>/spec.md`:
1. Creates a git worktree for `<branch>` using the existing worktree function in that file.
2. On success, spawns a pi terminal (via `lua/plugins/toggleterm/terms/init.lua`)
   with prompt `/implement @<filepath>` and cwd = the new worktree.

This is a scouting report only — no files were modified.

## Files Retrieved

1. `lua/my/git.lua` (whole file, 161 lines) — the file to change. Contains `M.create_worktree(branch, on_success)` and `M.create_worktree_from_input(cb)` plus helpers `link_artifacts`, `get_default_file`, `get_repo_name`, `get_branch_name`, `path_exists`, `relative_path`.
2. `lua/plugins/toggleterm/terms/init.lua` (whole file) — the term module to spawn pi from. Exposes `M.run(query)`, `M.focus(query)`, `M.toggle(query)`, `M.prepare(query)`, `M.send_str(query, str)`, etc., all built on a query/filter mechanism.
3. `lua/plugins/toggleterm/config.lua` (whole file) — `config.commands` registry, `screen_manifests.pi`, and the existing `implement` command that already uses `my.git.create_worktree` (a strong precedent for this feature).
4. `lua/plugins/toggleterm/terms/create_term.lua` (whole file) — low-level `Terminal:new` wrapper; honors `opts.dir` as cwd, `opts.cmd`, `on_exit` policies.
5. `lua/plugins/toggleterm/terms/get_commands.lua` — command items are keyed, given `dir` (defaults to `vim.fn.getcwd()`), hashed as `dir:key:instance_count`.
6. `lua/plugins/toggleterm/terms/get_query_fn.lua` — query filter semantics (fields matched by equality or function conditions; `prompt` ignored by filter).
7. `lua/plugins/toggleterm/terms/utils.lua` — `max_of`, `compose_gt`, `gt_field`, `lt_field` used to pick best command.
8. `lua/my/parameters.lua` — `M.dirs.artifacts = ~/projects/notes/main/dev/artifacts`; `M.ai_config.chat = personal("toggleterm", "sidekick")`; `M.reverse` etc.
9. `tests/my/git_spec.lua` (head 60 lines) — existing MiniTest-based harness mocking `vim.fn`/`vim.uv`/`vim.ui.input` and `package.loaded["my.parameters"]` / `["my.create"]`; new tests for the feature should follow this pattern.
10. `scripts/test` — test runner: `exec nvim -l tests/minit.lua -- "$@"` (minit framework).
11. `docs/agents/issue-tracker.md`, `docs/agents/domain.md` — issue specs live at `.artifacts/<feature-slug>/spec.md`; domain docs currently minimal (CONTEXT.md/ADR absent → no conflicts flagged).
12. `.artifacts` — verified symlink in this repo: `~/projects/nvim/main/.artifacts -> ../../notes/main/dev/artifacts/nvim`.

## Key Code

### Worktree creation — `lua/my/git.lua`

```lua
function M.create_worktree(branch, on_success)
	local toplevel = vim.trim(vim.fn.system("git rev-parse --show-toplevel"))
	if vim.v.shell_error ~= 0 then ... return end
	toplevel = vim.fs.normalize(toplevel)

	local current_file = vim.fn.expand("%:p")          -- must be non-empty
	current_file = vim.fn.normalize(current_file)
	local rel_path = current_file:sub(#toplevel + 2)  -- e.g. ".artifacts/<branch>/spec.md"

	local parent = vim.fs.dirname(toplevel)
	local worktree_path = parent .. "/" .. branch     -- sibling of repo root

	vim.fn.system({ "git", "fetch", "origin", branch })
	vim.fn.system({ "git", "rev-parse", "--verify", "origin/" .. branch })
	local use_remote = vim.v.shell_error == 0
	local cmd = { "git", "worktree", "add", worktree_path }
	-- appends branch, or "-b" branch when no remote branch exists
	...
	link_artifacts(worktree_path, get_repo_name(worktree_path, branch), branch)
	on_success(get_default_file(worktree_path, rel_path))
end
```

Key behaviors/constraints:
- `rel_path` is derived from the current buffer; for a buffer opened as `<repo>/.artifacts/<branch>/spec.md` it yields `.artifacts/<branch>/spec.md` (buffer path, symlink not resolved by `expand("%:p")`).
- `link_artifacts` creates `.artifacts` symlink inside the new worktree pointing to `artifacts/<repo>/<branch-dir>` where branch dirs are `branch:gsub("/", "-")`.
- `get_default_file(worktree_path, rel_path)` returns the spec path only if `filereadable`; otherwise falls back to `README.md`/first tracked file. The new callback should build its own command from the worktree path + `.artifacts/<branch>/spec.md` rather than relying on the default-file fallback.
- `link_artifacts` early-returns if the `.artifacts` symlink already exists (no error); it is created before `on_success` runs.

### Term spawning — `lua/plugins/toggleterm/terms/init.lua`

- `M.prepare(query)`, `M.focus(query)`, `M.toggle(query)` resolve an item via `with_query(query, cb)`.
- `normalize_query` defaults `query.dir = { vim.fn.getcwd(), vim.env.HOME }`; a filter matches items by field equality (`get_query_fn`).
- Items come from `config.commands` (via `get_commands`), each with `key`, `cmd` (string | function(cb)), `dir`, `hash = dir:key:instance_count`.
- `make_item` / `create_and_notify` → `create_term(item, ...)` → `Terminal:new` with `opts.dir` as cwd; `term.focus()` (or `toggle`) opens the window.
- `M.send_str(query, str)` sends keys to the focused term; `str` may be a function receiving `(ctx, instance)`.

### Direct low-level option — `create_term.lua`

`create_term(opts, send, prepare, min_runtime)` where `opts = { cmd = ..., dir = <cwd>, on_exit = ..., screen_manifest = ... }` returns `{ toggle, focus, send_str, read, restart, is_in_view }`. A new function could bypass the command registry and call this directly with `dir = worktree_path`, then `term.focus()`.

### Existing precedent — `config.lua` `implement` command (lines ~155-166)

```lua
implement = personal({
	priority = -1,
	cmd = function(cb)
		local branch = vim.fn.expand("%:t:r")
		return require("my.git").create_worktree(branch, function()
			return cb(string.format("p %q", table.concat(vim.fn.getline(1, "$"), "\n")))
		end)
	end,
	tag = "agent",
	screen_manifest = screen_manifests.pi,
}),
```

- Precedent for calling `create_worktree` from a `cmd` function and feeding the result into a pi (`p`) command via `cb`.
- Pi binary is `p` (config `pi = { cmd = "p", ... }`); prompt text is passed as an argument to `p`.
- New feature differs: prompt is a fixed template `/implement @<filepath>` (not file contents), and cwd must be the worktree not `vim.fn.getcwd()`.

## Architecture / Data Flow

```
user edits  <repo>/.artifacts/<branch>/spec.md
        │  (.artifacts is a symlink → ~/projects/notes/main/dev/artifacts/<repo>/<branch>/spec.md)
        ▼
new fn in lua/my/git.lua
        ├─ match current buffer path against ".artifacts/<branch>/spec.md"  (branch = dir name, "/" → "-" in artifact dirs)
        ├─ M.create_worktree(branch, on_success)
        └─ on_success(worktree_file):
              spawn pi term:
                 cmd       = "p /implement @<filepath>"
                 dir/cwd   = <parent-of-repo>/<branch>   (new worktree)
                 on_exit   = "keep" (per existing agent commands)
                 screen_manifest = screen_manifests.pi
```

Two viable spawn paths:
- **Registry path:** inject a transient command item (key like `implement-spec`) into `config.commands` whose `cmd` is a function calling `create_worktree` and `cb("p /implement @...")`, then `terms.prepare({ key = "implement-spec", dir = worktree })` / `terms.focus(...)`. Requires `dir` filter and cache concerns (`pkg_cache` per-cwd in `get_commands`).
- **Direct path:** in the worktree-success callback call `create_term({ cmd = string.format("p /implement @%s", filepath), dir = worktree_path, on_exit = "keep", screen_manifest = screen_manifests.pi }, ...)` then `term.focus()` — simpler, fewer cache/registry interactions.

Path matching note: `%:p` yields the symlinked buffer path (`<repo>/.artifacts/<branch>/spec.md`). Matching should accept the `.artifacts/` form; the resolved form `dev/artifacts/<repo>/<branch>/spec.md` appears only if the buffer was opened via the real path (edge case). Recommend `vim.fn.matchstr(vim.fn.expand("%:p"), [[.artifacts/\([^/]*\)/spec\.md$]])` or `vim.fn.patmatch` glob.

## Tests

- Runner: `scripts/test` → `nvim -l tests/minit.lua -- <spec paths>`. Existing specs: `tests/my/git_spec.lua`, `tests/toggleterm/terms_spec.lua`, `tests/toggleterm/create_term_spec.lua`, etc.
- Mock pattern in `tests/my/git_spec.lua`: `MiniTest.new_child_neovim`, restart with `-u NONE`, set `package.path`, stub `package.loaded["my.parameters"]` and `package.loaded["my.create"]`, mock `vim.v.shell_error`, `vim.fn.system`, `vim.fn.expand`, `vim.uv.fs_*`, `vim.ui.input`, `vim.notify`, `vim.fn.mkdir/rename/filereadable/isdirectory`.
- New tests should extend `tests/my/git_spec.lua` (path-matching + create_worktree invocation) and possibly `tests/toggleterm/terms_spec.lua` (spawn with dir/prompt), mocking `require("plugins.toggleterm.terms.create_term")`.

## Start Here

Open `lua/my/git.lua` — the new function belongs there (task: "using the function in this file"). Then read `lua/plugins/toggleterm/config.lua` lines ~150-170 (existing `implement`) to mirror the spawn idiom. Read `tests/my/git_spec.lua` fully before writing tests.

## Constraints / Risks / Open Decisions

1. **Function shape**: new public function in `M` (e.g. `M.implement_spec()` or `M.worktree_from_spec()`); must no-op (notify) when current file doesn't match `.artifacts/<branch>/spec.md`, or when `create_worktree` fails (it already notifies + returns nil).
2. **`@<filepath>` semantics** — needs a decision: relative to worktree (`.artifacts/<branch>/spec.md`, consistent with cwd = worktree) vs absolute path of the original file. Relative-to-worktree is strongly implied by "the new worktree as cwd". The worktree's `.artifacts` symlink is created by `link_artifacts` before `on_success`, so the relative path is addressable.
3. **Shell quoting** of `<filepath>` in `"p /implement @%s"` — use `vim.fn.shellescape` or `%q`-style quoting if spaces are possible (existing code uses `string.format("p %q", ...)`; note `%q` quotes but filepath may itself contain `"`).
4. **Spawn mechanism choice** (registry-vs-direct, see above) — direct `create_term` + `focus` is simplest; registry path keeps term history/panel integration (`history.insert` on create) but needs a command item and dir-aware filter. `terms.prepare`/`focus` with `dir = { worktree }` filter works only if a matching command item exists; `get_commands` derives items from `config.commands` with `dir` defaulting to current cwd → the worktree dir must be set explicitly on the item.
5. **Branch extraction**: artifact dirs normalize `/` → `-` (`link_artifacts` gsub) and `create_worktree` uses the raw branch in `git worktree add`, so a branch `foo/bar` maps to artifact dir `foo-bar`. Match on the artifact dir name as-is; the user asked for `<branch>` matching — flag multi-segment branch support as an open question (gsub-back is lossy).
6. **`create_worktree` side effects**: runs `git fetch origin <branch>`; `on_success` receives `get_default_file(...)` which may be README (fallback) — the new callback should use the worktree `.artifacts/<branch>/spec.md` path directly, not the passed default file, unless the default-file lookup is intentional.
7. **No staged files**: working tree is clean (`git status --short` empty, branch `main`). No changes made by this scout.
8. **Test command unverified end-to-end** (budget cutoff before running): `scripts/test` presence confirmed and content read; full suite run was not executed.