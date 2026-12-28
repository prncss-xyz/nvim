# Code Context — git.lua worktree + Pi spawn (terms.spawn) enabling task

Scout scope: `lua/my/git.lua` and its call sites/tests, worktree/branch/artifact-path/shell-escaping/Pi-launch patterns needed for: `git`-side exported function taking optional `.artifacts/<branch>/spec.md`, creating the branch worktree, then `terms.spawn({ cmd, dir })` opening a fresh tracked terminal in the worktree running Pi with `/implement @<filepath>`.

## Files Retrieved

1. `lua/my/git.lua` (whole file, 205 lines) — the target module. Contains `M.clone_github()`, `M.create_worktree(branch, on_success)` (line 160), `M.create_worktree_from_input(cb)` (line 205). Privates: `path_exists`, `relative_path`, `get_repo_name`, `get_branch_name`, `link_artifacts`, `get_default_file`.
2. `tests/my/git_spec.lua` (whole file, ~250 lines) — MiniTest child-Neovim harness stubbing `vim.fn.system`, `vim.notify`, `vim.uv` fns, `package.loaded["my.parameters"]`, `package.loaded["my.create"]`; single `run_git_case(config)` helper for both `clone` and `worktree` operations.
3. `plugin/keymaps.lua` (lines 54-60) — `file..w` ("Create Worktree") → `create_worktree_from_input(function(default_file) require("my.create").create(vim.fn.fnameescape(default_file)) end)`.
4. `lua/plugins/toggleterm/config.lua` (lines 140-180) — command registry incl. `pi = { priority=3, cmd="p", tag="agent", screen_manifest=screen_manifests.pi }` and the `implement` command (line 158) which is the closest existing analog: creates a worktree from the current file's stem (`%:t:r`) then feeds the whole buffer as Pi prompt via `string.format("p %q", ...)`.
5. `lua/my/parameters.lua` (whole file) — `dirs.projects = ~/projects`, `dirs.artifacts = ~/projects/notes/main/dev/artifacts`; keymap domain/theme layout (`domain.git = "oh"`, `domain.ai = "oa"`).

## Key Code

`lua/my/git.lua` — worktree creation core (the integration point for the new function):

```lua
function M.create_worktree(branch, on_success)
    local toplevel = vim.trim(vim.fn.system("git rev-parse --show-toplevel"))
    ...
    local parent = vim.fs.dirname(toplevel)
    local worktree_path = parent .. "/" .. branch
    vim.fn.system({ "git", "fetch", "origin", branch })
    vim.fn.system({ "git", "rev-parse", "--verify", "origin/" .. branch })
    local use_remote = vim.v.shell_error == 0
    local cmd = { "git", "worktree", "add", worktree_path }
    if use_remote then cmd[#cmd+1] = branch else cmd[#cmd+1] = "-b"; cmd[#cmd+1] = branch end
    ...
    link_artifacts(worktree_path, get_repo_name(worktree_path, branch), branch)
    on_success(get_default_file(worktree_path, rel_path))   -- <-- only the FILE path is passed
end
```

Artifacts symlink convention (`link_artifacts`, line 95): `worktree/.artifacts` → symlink to `artifacts/<repo>` (`relative_path`-based); per-branch dir is `artifacts/<repo>/<branch:gsub("/","-")>`. So inside the worktree the spec path is exactly `.artifacts/<branch>/spec.md` — matches the task description. Note: `on_success` receives the *default file path*, not the worktree root; `worktree_path` is computed locally and not exposed — the new function needs it (see risks).

Existing worktree + Pi prompt analog (`lua/plugins/toggleterm/config.lua`):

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

Pi launcher fact: Pi runs via shell command `p` (see `pi` entry); prompt is appended after it on the same shell string. `string.format("%q")` is the established quoting convention for embedding prompt/file text (vim.fn.shellescape is used for paths in `clone_github`'s `cd ... && gh ...` string form).

Test harness pattern (`tests/my/git_spec.lua` pre_case): restart child with `-u NONE`, prepend `lua/?.lua` to package.path, then stub `package.loaded["my.parameters"] = { dirs = { projects = "/projects", artifacts = "/artifacts" } }`, `package.loaded["my.create"]`, `vim.fn.system` (table form keyed by `table.concat(cmd, " ")`, sets `vim.v.shell_error` from response tables), `vim.notify`, `vim.fn.mkdir/rename/filereadable/isdirectory/shellescape/fnameescape/expand`, `vim.uv.fs_lstat/fs_symlink`. Worktree cases key commands as e.g. `"git worktree add /repos/feature -b feature"`. Stubs include vestigial `--git-common-dir` lookup keys not called by current git.lua (get_repo_name is now pure-fs-basename based).

## Architecture

- Keymap/command → `require("my.git").create_worktree(branch, cb)` → `git worktree add <parent>/<branch>` (+fetch/verify origin) → `link_artifacts` (creates `artifacts/<repo>/<branch>`, symlinks `worktree/.artifacts`) → `cb(default_file_path)`.
- Toggleterm side: `config.commands` `cmd` may be a `function(cb)` (as `implement` does) or a string/function returning `{cmd=...}`; the `cb` returns the shell string. `cmd="p"` is the Pi binary; agent terminals carry `tag="agent"`, `screen_manifest=screen_manifests.pi`.
- Planned terms.spawn (supervisor-confirmed): new `M.spawn({ cmd = shell-string, dir = absolute-existing-path })` in `lua/plugins/toggleterm/terms/init.lua`, always-fresh + tracked instance, opens and focuses, invalid input → `vim.notify(..., vim.log.levels.ERROR)`, no return-value contract, cmd-derived label. It routes through the existing `create_term` pipeline (`lua/plugins/toggleterm/terms/create_term.lua`, `opts_.dir = opts_.dir or vim.fn.getcwd()`).

## Start Here

`lua/my/git.lua` (`create_worktree`, line 160). The new exported function wraps this; decide first how the callback gains access to `worktree_path` (see risks). Then `lua/plugins/toggleterm/config.lua` `implement` command for the canonical "worktree → Pi prompt string" idiom, then `tests/my/git_spec.lua` to add cases in the established `run_git_case` shape.

## Constraints / Risks

- `on_success` gets only the default file path; the worktree root is computed but never passed out. New function needs the root for `dir=`. Options: append a second callback arg (backward compatible — existing callbacks take one arg), or have the new function recompute `worktree_path` with the same `parent .. "/" .. branch` logic. **Risk: medium — refactor of the callback contract or duplicated logic.**
- `git worktree add` fails if the worktree path already exists (no exists-check today; failure path notifies ERROR). Re-running the new function for the same branch will fail unless pre-checked.
- Branch name derivation from spec path: `.artifacts/<branch>/spec.md` → branch `:gsub("/","-")` in artifact dirs but git branch names can contain `/`; link_artifacts handles it, but the branch string must be extracted from the filepath before `create_worktree`.
- `terms.spawn` requires an existing absolute dir (supervisor decision) — the worktree is created by git first, so ordering must be: create_worktree completes → spawn with worktree root. `ensure_dir` in the toggleterm pipeline should be a no-op here.
- `cmd` is a shell string; embed the spec path with `string.format("p /implement @%s", path)` or `%q`. Spec path is relative to worktree root (`.artifacts/<branch>/spec.md`), resolvable because the symlink is created by `link_artifacts` before the callback.
- Existing tests may contain stale `--git-common-dir` stub keys (harmless, current impl is fs-basename based); when adding cases, follow the `table.concat(cmd, " ")` key convention exactly.
- No files modified in this scout. Acceptability: no commits unless asked; new tests live in `tests/my/git_spec.lua` (+ `tests/toggleterm/` for spawn).

## Remaining Product Decisions (open, for planner)

1. New function name/signature in `git.lua` (e.g. `M.implement_spec(spec_path)` vs `M.spawn_pi_worktree(filepath)`); optional filepath = `vim.ui.input` prompt or default `.artifacts/<branch>/spec.md` from current buffer?
2. Branch extracted from the spec path (`.artifacts/<branch>/spec.md` → segment 2) vs passed separately.
3. Worktree-already-exists handling: reuse existing worktree (git worktree list lookup) or fail with ERROR notify?
4. Callback contract change to expose `worktree_path` (append arg vs recompute).
5. Relationship to the existing `implement` toggleterm command (replace/supersede vs coexist).