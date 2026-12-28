# Test Failure Analysis: `tests/my/git_spec.lua` vs `lua/plugins/toggleterm/terms/git.lua`

Date: analysis run against `main` (HEAD `6aa8d90`). The repo has unrelated uncommitted
changes (`lua/plugins/toggleterm/config.lua`, `init.lua`, deleted `prompt_utils.lua`,
untracked `helpers/`) that do **not** touch the git module (`git diff HEAD -- lua/plugins/toggleterm/terms/git.lua` is empty).

## Root cause

Commit `b9e9a17` ("ongoing work", Thu Sep 10 2026) **moved and rewrote** the module:
`lua/my/git.lua` → `lua/plugins/toggleterm/terms/git.lua` (137 lines changed: +82/‑99).
The only thing updated in the spec at that commit was the require path (4-line diff,
`my.git` → `plugins.toggleterm.terms.git`). Every behavioral expectation in the spec still
targets the **old** implementation, so 9 of 11 cases fail today; the 2 that pass are the ones
that take the synchronous "existing worktree dir" branch.

Behavior removed/changed by the rewrite (implementation is correct per the task's assumption):

1. **Artifact linking removed.** The old module had `link_artifacts()`: `vim.fn.mkdir(<artifacts>/<repo>/<branch>, "p")` +
   `vim.uv.fs_symlink(<relative>, <repo_root>/.artifacts)` after clone and after worktree add,
   plus `path_exists`/`relative_path`/`get_repo_name`/`get_branch_name` helpers. The current module
   (lines 1-174) has none of this. Clone now only does `mkdir(repo_dir, "p")`; worktree creation
   only adds the worktree.
2. **Async `vim.system`.** Old `create_worktree` ran `git fetch`, `git rev-parse --verify`,
   `git branch --list`, `git worktree add` synchronously via `vim.fn.system`. The new `add_worktree`
   (lines 11-34) runs them via `vim.system(..., vim.schedule_wrap(...))` — async, callbacks deferred.
   The spec only mocks `vim.fn.system`, so the worktree-add chain now executes **real** git commands
   against the fake paths and its results arrive after `run_git_case` returns (`result.success == nil`,
   `result.system` misses the adds).
3. **Command shape changed.** New `add_worktree` prepends `-C <repo_root>` to every git command and
   fetches first: `git -C <toplevel> fetch origin <branch>` → `git -C <toplevel> rev-parse --verify origin/<branch>`
   → (if no remote) `git -C <toplevel> rev-parse --verify <branch>` → `git -C <toplevel> worktree add <path> [-b] <branch>`.
   Old config keys like `"git rev-parse --verify origin/feature"` and `"git branch --list feature"` no longer match.
4. **`--git-common-dir` discovery never existed** in the current (or immediately previous) module. Cases
   8 and 11 mock `git rev-parse --path-format=absolute --git-common-dir` / `--git-common-dir` — these keys
   are dead config in the mock; the cases only failed on artifact assertions.

## Files retrieved

1. `lua/plugins/toggleterm/terms/git.lua` (lines 1-174) — current implementation (was `lua/my/git.lua`).
   - `run()` lines 7-10: `vim.system(cmd, { text = true }, vim.schedule_wrap(...))`.
   - `add_worktree()` lines 11-34: the async fetch/verify/add chain with `-C <repo_root>`.
   - `clone_github()` lines 92-142: sync `vim.fn.system` for `gh`/`ls-files`; no artifact setup.
   - `create_worktree()` lines 144-173: sync checks for existing dir (`rev-parse --show-toplevel`,
     `branch --show-current`), then `add_worktree`; success callback `on_success(file, worktree_path)`.
2. `tests/my/git_spec.lua` (lines 1-299) — the failing spec.
3. `lua/plugins/toggleterm/terms/artifact_cwd.lua` (lines 1-107) — the module that replaced artifact
   *resolution* (no symlink creation; `resolve`/`for_checkout` just compute paths under `dirs.artifacts`).
4. `tests/toggleterm/prompts_spec.lua` (lines 25-60) — repo precedent for overriding `vim.schedule`
   to make deferred callbacks deterministic; the same technique fixes the async gap here.
5. `tests/minit.lua` — mini.test runner; `scripts/test` runs `nvim -l tests/minit.lua -- <spec>`.
6. `lua/plugins/toggleterm/terms/git.lua` @ `b9e9a17^` (old `lua/my/git.lua`) — the behavior the spec was written against.

## Current failures (baseline: `./scripts/test tests/my/git_spec.lua` → 9 FAIL / 2 pass)

Passing today: `existing expected worktree is reused` (line 159) and
`occupied expected path reports an error` (line 179) — both take the synchronous existing-dir branch.
All other cases fail:

| Case | Line | Failure | Reason |
|---|---|---|---|
| clone creates repository artifacts before opening a file | 103-107 | mkdir[2] `{"/artifacts/repo/main","p"}` missing; symlink missing | artifact linking removed |
| new repository creates artifacts at its final path | 122 | `result.mkdir[2]` is nil | artifact mkdir removed |
| existing repository artifacts are untouched | 137 | `#result.mkdir` is 1, not 2 | artifact mkdir removed |
| worktree links artifacts relatively to the main repository | 155 | symlink missing; success nil | artifact link + async chain never completes |
| existing local branch is checked out instead of recreated | 212-213 | success nil; command assertion key mismatch | async + `-C` command shape |
| linked worktree resolves artifacts from the common git directory | 230 | symlink missing | artifact link removed (`--git-common-dir` never exists) |
| existing worktree artifact path is untouched | 247-248 | success nil | async chain never completes |
| artifact setup failures warn without changing success | 261 | `clone.notify[1]` is nil | no artifact code ⇒ no WARN notify |
| worktree artifact setup does not depend on common git directory discovery | 294 | symlink missing | artifact link removed |

## Recommended exact test updates (validated)

I wrote the full proposed spec to `/tmp/proposed_git_spec.lua` and ran it with the repo's runner:
**10/10 pass, 0 fails.** Edit `tests/my/git_spec.lua` to match it. Summary of changes:

### Harness (`run_git_case`, lines 4-88)
- **Mock `vim.system` and make the deferred chain synchronous** (this is the one structural change):
  ```lua
  vim.schedule = function(callback) callback() end   -- resolves vim.schedule_wrap in run()
  local function mock_system(command)
      table.insert(calls.system, command)
      local key = type(command) == "table" and table.concat(command, " ") or command
      return config.system and config.system[key] or ""
  end
  vim.fn.system = function(command)
      local response = mock_system(command)
      vim.v.shell_error = type(response) == "table" and response.error or 0
      if type(response) == "table" then return response.output or "" end
      return response or ""
  end
  vim.system = function(command, _, callback)
      local response = mock_system(command)
      callback({
          code = type(response) == "table" and response.error or 0,
          stdout = type(response) == "table" and response.output or response or "",
          stderr = "",
      })
  end
  ```
  Same technique as `tests/toggleterm/prompts_spec.lua:33,55`. This makes `calls.success` populate
  synchronously again, so the `child.lua_get(...)` pattern is unchanged.
- Delete the now-dead mocks: `vim.uv.fs_lstat` / `config.existing`, `vim.uv.fs_symlink` /
  `config.symlink_failure`, `config.mkdir_failure`. Keep `calls.symlink = {}` and assert `{}` to pin
  "no artifact linking". Keep `vim.fn.shellescape` (`"'" .. value .. "'"`) — it shapes the
  `cd '<projects>' && gh repo create ...` key.

### Per-case changes (recommended rewrite: 10 cases; drop 1)
1. **clone creates repository artifacts before opening a file** → rename, e.g. `clone opens the default tracked file`.
   Config unchanged. Assert `assert.same({ { "/projects/owner/repo", "p" } }, result.mkdir)`,
   `assert.same({}, result.symlink)`, keep `created` assertion.
2. **new repository creates artifacts at its final path** → rename, e.g. `new bare repository is created publicly and opened`.
   Keep `directories = { ["/projects/repo"] = 1 }` and `gh repo view` error key. Replace `mkdir[2]` assertion with
   `assert.same({ { "/projects/repo", "p" } }, result.mkdir)`; add explicit key
   `["cd '/projects' && gh repo create 'repo' --public --clone"] = ""`; keep `created` assertion.
3. **existing repository artifacts are untouched** → rename, e.g. `clone skips artifact setup entirely`;
   drop `config.existing`; assert `assert.same(1, #result.mkdir)` and `assert.same({}, result.symlink)`.
4. **worktree links artifacts relatively to the main repository** → rename, e.g. `worktree is created for a new branch`.
   Replace symlink assertion with `assert.same({}, result.symlink)` and keep success assertion. Config keys
   become: `["git rev-parse --show-toplevel"] = "/repos/main\n"`,
   `["git -C /repos/main fetch origin feature"] = ""`,
   `["git -C /repos/main rev-parse --verify origin/feature"] = { error = 1 }`,
   `["git -C /repos/main rev-parse --verify feature"] = { error = 1 }`,
   `["git -C /repos/main worktree add /repos/feature -b feature"] = "ok"`,
   `["git -C /repos/feature ls-files"] = "lua/init.lua\n"`.
5. **existing expected worktree is reused** — unchanged (already passes).
6. **occupied expected path reports an error** — unchanged (already passes).
7. **existing local branch is checked out instead of recreated** — update keys to the `-C`/fetch shape
   (fetch ok, `origin/feature` error, `"git -C /repos/main rev-parse --verify feature" = "  feature\n"` ok,
   `"git -C /repos/main worktree add /repos/feature feature" = "ok"`) and change the command assertion to
   `assert.same("git -C /repos/main worktree add /repos/feature feature", table.concat(result.system[#result.system - 1], " "))`.
8. **linked worktree resolves artifacts from the common git directory** → rewrite as `worktree is created from a linked worktree`
   (current_file `/repos/feature/lua/init.lua`, toplevel `/repos/feature`, branch `next`, worktree path `/repos/next`).
   Delete all `--git-common-dir` keys. Assert `assert.same("/repos/next/lua/init.lua", result.success)` and `assert.same({}, result.symlink)`.
9. **existing worktree artifact path is untouched** → rename, e.g. `new worktree falls back to README.md when nothing is tracked`;
   drop `config.existing`. Keep config minus the artifact-related bits; assertions become
   `assert.same("/repos/feature/README.md", result.success)` and `assert.same({}, result.symlink)`.
10. **artifact setup failures warn without changing success** → replace with `worktree add failures notify without opening a file`:
    `["git -C /repos/main worktree add /repos/feature -b feature"] = { error = 1, output = "cannot mkdir" }`,
    then `assert.same(vim.log.levels.ERROR, result.notify[1][2])`,
    `assert.same("Failed to create worktree: cannot mkdir", result.notify[1][1])`, `assert.same(nil, result.success)`.
    This covers the only remaining notify path in the module (`lua/plugins/toggleterm/terms/git.lua:24-26`).
11. **worktree artifact setup does not depend on common git directory discovery** — **delete**. The behavior it
    guarded (`--git-common-dir` discovery) does not exist in the current module; all its keys are dead config.

Optional (cosmetic): the require can stay `plugins.toggleterm.terms.git`; consider relocating the spec to
`tests/toggleterm/git_spec.lua` to match the module's current home, but the runner globs `tests/**/*_spec.lua`, so it is not required.

## Key code (current implementation)

```lua
-- lua/plugins/toggleterm/terms/git.lua:7-10
local function run(command, callback)
	vim.system(command, { text = true }, vim.schedule_wrap(function(result)
		callback(result.code == 0, result.stdout or result.stderr or "")
	end))
end

-- lua/plugins/toggleterm/terms/git.lua:11-34  (add_worktree; note -C <repo_root> everywhere + fetch first)
run({ "git", "-C", repo_root, "fetch", "origin", branch }, function()
	run({ "git", "-C", repo_root, "rev-parse", "--verify", "origin/" .. branch }, function(remote_exists)
		-- ... local verify, then: { "git", "-C", repo_root, "worktree", "add", worktree_path, [ "-b" ], branch }
```

## Architecture / data flow
- `plugin/keymaps.lua:114,117` → `clone_github()` / `create_worktree_from_input()` → `create_worktree(branch, cb)`.
- Clone: sync `vim.fn.system` (`gh repo view`/`gh repo clone`/`gh repo create`) → `get_default_file()`
  (preferred → README.md → first `git ls-files` line → README fallback) → `require("my.create").create(...)`.
- Worktree: existing dir branch is fully sync (validated by the 2 passing cases); missing-dir branch is the
  async `add_worktree` chain, whose result feeds `on_success(get_default_file(worktree_path, rel_path), worktree_path)`.
- Artifacts: no creation/linking anywhere in this module anymore; `artifact_cwd.lua` only *resolves* artifact paths.

## Start here
Open `lua/plugins/toggleterm/terms/git.lua` first (lines 1-34 and 92-173) to see the current call shapes,
then update the harness in `tests/my/git_spec.lua` lines 4-88 (mock `vim.system` + `vim.schedule`), then fix
the per-case config keys/assertions per the table above. The complete validated replacement is at
`/tmp/proposed_git_spec.lua` (10/10 pass).

## Residual risks
- The `vim.schedule = function(cb) cb() end` override is a global child monkey-patch; it is safe for this
  module's current call path (validated), but would silently break determinism if the module adds other
  `vim.schedule`/`vim.defer_fn` usage. Precedent exists in `tests/toggleterm/prompts_spec.lua`.
- The `vim.system` mock assumes the 3-arg call `vim.system(cmd, opts, callback)`; a signature change
  would misassign args (guarded partially by `#result.system` counts asserted in cases 5/7).
- Async regressions in the real (unmocked) `add_worktree` are not covered by these unit tests; the mocked
  chain only proves command order/shape, not real git behavior.