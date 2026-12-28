Findings were already gathered and persisted to `/home/prncss/projects/nvim/main/.pi-subagents/artifacts/outputs/8430dc5c/context.md`. Summary below.

# Code Context — git.lua worktree + Pi spawn (terms.spawn) enabling task

## Files Retrieved
1. `lua/my/git.lua` (whole file) — target module. `M.clone_github()`, `M.create_worktree(branch, on_success)` (line 160), `M.create_worktree_from_input(cb)` (line 205); privates `path_exists`, `relative_path`, `get_repo_name`, `get_branch_name`, `link_artifacts`, `get_default_file`.
2. `tests/my/git_spec.lua` (whole file) — MiniTest child-Neovim harness with single `run_git_case(config)` helper stubbing `vim.fn.system`, `vim.notify`, `vim.uv.*`, `package.loaded["my.parameters"]`, `package.loaded["my.create"]`.
3. `plugin/keymaps.lua` (lines 54-60) — `file..w` ("Create Worktree") → `create_worktree_from_input(cb)`.
4. `lua/plugins/toggleterm/config.lua` (lines 140-180) — `pi = { priority=3, cmd="p", tag="agent", screen_manifest=screen_manifests.pi }`; the `implement` command (line 158) is the closest analog: worktree from file stem (`%:t:r`) then `string.format("p %q", buffer contents)` as Pi prompt.
5. `lua/my/parameters.lua` — `dirs.projects = ~/projects`, `dirs.artifacts = ~/projects/notes/main/dev/artifacts`; keymap domains (`domain.git = "oh"`).

## Key Code

`create_worktree` core (integration point):
```lua
local parent = vim.fs.dirname(toplevel)
local worktree_path = parent .. "/" .. branch
-- git fetch origin <branch>; rev-parse --verify origin/<branch>; git worktree add <path> [-b <branch>|<branch>]
link_artifacts(worktree_path, get_repo_name(worktree_path, branch), branch)
on_success(get_default_file(worktree_path, rel_path))   -- only FILE path passed, not worktree root
```

Artifacts symlink convention (`link_artifacts`, line 95): `worktree/.artifacts` → symlink to `artifacts/<repo>`; per-branch dir `artifacts/<repo>/<branch:gsub("/","-")>`. So inside a worktree the spec path is exactly `.artifacts/<branch>/spec.md`, matching the task.

Existing worktree→Pi idiom (`toggleterm/config.lua`):
```lua
implement = personal({
    priority = -1,
    cmd = function(cb)
        local branch = vim.fn.expand("%:t:r")
        return require("my.git").create_worktree(branch, function()
            return cb(string.format("p %q", table.concat(vim.fn.getline(1, "$"), "\n")))
        end)
    end,
    tag = "agent", screen_manifest = screen_manifests.pi,
}),
```
Pi is launched via shell command `p` with the prompt appended; `%q`/`vim.fn.shellescape` are the established quoting conventions.

## Architecture
Keymap/command → `create_worktree(branch, cb)` → `git worktree add parent/<branch>` (+fetch/verify) → `link_artifacts` (creates `artifacts/<repo>/<branch>`, symlinks `worktree/.artifacts`) → `cb(default_file_path)`. Toggleterm side: `cmd` may be `function(cb)`; agent terminals use `tag="agent"`, `screen_manifest=screen_manifests.pi`. Planned `terms.spawn({ cmd, dir })` (supervisor-confirmed: fresh+tracked, opens+focuses, ERROR-notify on invalid, no return contract, cmd-derived label) routes through existing `create_term` pipeline (`lua/plugins/toggleterm/terms/create_term.lua`, `opts_.dir = opts_.dir or vim.fn.getcwd()`).

## Start Here
`lua/my/git.lua` `create_worktree` (line 160) — the new exported function wraps this; decide first how the callback gains access to `worktree_path` (risk below). Then `toggleterm/config.lua` `implement` for the prompt idiom, then `tests/my/git_spec.lua`.

## Constraints / Risks
- **Medium**: `on_success` receives only the default file path; `worktree_path` is local. New `dir=` needs the root — append a second callback arg (backward compatible) or recompute `parent .. "/" .. branch`.
- `git worktree add` fails if the worktree path exists; no exists-check today (ERROR notify path). Re-run on same branch fails unless pre-checked.
- Branch must be extracted from the spec path (`.artifacts/<branch>/spec.md` → segment 2); artifact dirs gsub `/`→`-` but git branch names may contain `/`.
- `terms.spawn` requires existing absolute dir ⇒ create_worktree must complete before spawn; `ensure_dir` then no-ops.
- Spec path is relative to worktree root and resolvable because `link_artifacts` runs before the callback.
- Tests may contain vestigial `--git-common-dir` stub keys (current impl is fs-basename based, harmless); follow `table.concat(cmd, " ")` key convention in new cases.

## Open Product Decisions
1. New function name/signature (e.g. `M.implement_spec(spec_path)` vs `M.spawn_pi_worktree(filepath)`); optional filepath default/prompt.
2. Branch derived from spec path vs passed separately.
3. Worktree-exists handling: reuse existing vs ERROR notify.
4. Callback contract change to expose `worktree_path` (append arg vs recompute) — my recommendation: append second arg, backward compatible.
5. Relationship to existing `implement` command (supersede vs coexist).

No tools were called in this revival; findings are from the completed scout.