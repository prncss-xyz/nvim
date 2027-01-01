local T = MiniTest.new_set()

T["bwrap sandbox binds linked worktree metadata"] = function()
	local root = vim.fn.tempname()
	local main = root .. "/main"
	local worktree = root .. "/worktree"
	vim.fn.mkdir(main, "p")
	local function git(args)
		local output = vim.fn.system(vim.list_extend({ "git" }, args))
		assert(vim.v.shell_error == 0, output)
	end
	git({ "-C", main, "init", "-q" })
	git({
		"-C",
		main,
		"-c",
		"commit.gpgsign=false",
		"-c",
		"user.name=Test",
		"-c",
		"user.email=test@example.com",
		"commit",
		"-q",
		"--allow-empty",
		"-m",
		"initial",
	})
	git({ "-C", main, "worktree", "add", "-q", "-b", "sandbox-test", worktree })

	local item = require("neoplane.middlewares.sandbox")({
		sandbox = "bwrap",
		agent = "codex",
		cwd = worktree,
		artifacts_dir = root,
		projects_dir = root,
		cmd = { "true" },
	})
	local common = main .. "/.git"
	local worktree_git = common .. "/worktrees/worktree"
	local function has_bind(path)
		for i = 1, #item.cmd - 2 do
			if item.cmd[i] == "--bind" and item.cmd[i + 1] == path and item.cmd[i + 2] == path then
				return true
			end
		end
		return false
	end
	assert(has_bind(common))
	assert(has_bind(worktree_git))
	assert.same({ "--", "true" }, vim.list_slice(item.cmd, #item.cmd - 1))
	assert(item.sandbox == nil)
	vim.fn.delete(root, "rf")
end

T["bwrap sandbox binds project-dependent writable dirs"] = function()
	local projects = vim.fn.tempname()
	local function binds(project)
		local cwd = vim.fs.joinpath(projects, project, "main")
		vim.fn.mkdir(cwd, "p")
		local cmd = require("neoplane.middlewares.sandbox")({
			sandbox = "bwrap",
			cwd = cwd,
			artifacts_dir = projects,
			projects_dir = projects,
			cmd = { "true" },
		}).cmd
		local function has_bind(path)
			path = vim.fs.joinpath(projects, path)
			for i = 1, #cmd - 2 do
				if cmd[i] == "--bind" and cmd[i + 1] == path and cmd[i + 2] == path then return true end
			end
			return false
		end
		return { skills = has_bind("skills/main"), nvim = has_bind("nvim/main") }
	end
	assert.same({ skills = true, nvim = true }, binds("foo.nvim"))
	assert.same({ skills = true, nvim = true }, binds("dotfiles"))
	assert.same({ skills = true, nvim = false }, binds("foo"))
	vim.fn.delete(projects, "rf")
end

T["bwrap sandbox lets agents receive Plannotator Inbox replies"] = function()
	local root = vim.fn.tempname()
	vim.fn.mkdir(root, "p")
	local cmd = require("neoplane.middlewares.sandbox")({
		sandbox = "bwrap",
		cwd = root,
		artifacts_dir = root,
		projects_dir = root,
		cmd = { "true" },
	}).cmd
	local bound = {}
	for i = 1, #cmd - 2 do
		if cmd[i] == "--bind" and cmd[i + 1] == cmd[i + 2] then bound[cmd[i + 1]] = true end
	end
	local data = vim.fs.abspath("~/.plannotator")
	assert(bound[data .. "/claude-code-mod"])
	assert(bound[data .. "/inbox/claims"])
	assert(bound[data .. "/inbox/leases"])
	assert(not bound[data])
	assert(not bound[data .. "/inbox"])
	vim.fn.delete(root, "rf")
end

return T
