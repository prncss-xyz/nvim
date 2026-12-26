local personal = require("my.conds").personal
local dirs = require("my.parameters").dirs
local do_not_replace_types = require("my.parameters").open_files_do_not_replace_types
local notify = require("my.notify")
local prompt_utils = require("neoplane.helpers.prompt")

local env = {
	NEOMUX_CTX = [[
Save deliverables for the user, such as plans, reports, screenshots, and reusable scripts, in `{artifacts}`.
Save temporary working files, such as logs, scratchpads, and throwaway scripts, in `/tmp`. Retaining evidence does not make it a user-facing deliverable.
]],
}

local plain_agent_command = { env = env }

local sandboxed_agent_command = {
	sandbox = "bwrap",
	env = env,
}

local keyed_agent_command = vim.tbl_extend("force", sandboxed_agent_command, {
	env = vim.tbl_extend("force", env, {
		EXA_API_KEY = "{pass:exa.ai/juliette.lamarche.xyz@gmail.com}",
		TAVILY_API_KEY = "{pass:tavily.com/juliette.lamarche.xyz@gmail.com/keys/nvim}",
		GROQ_API_KEY = "{pass:groq.com/juliette.lamarche.xyz@gmail.com/keys/nvim}",
		CEREBRAS_API_KEY = "{pass:cerebras.ai/key/prncss-xyz}",
		CODESTRAL_API_KEY = "{pass:mistral.ai/juliette.lamarche.xyz@gmail.com/keys/codestral}",
		MISTRAL_API_KEY = "{pass:mistral.ai/juliette.lamarche.xyz@gmail.com/keys/nvim}",
		OPENROUTER_API_KEY = "{pass:openrouter.ai/keys/prncss-xyz}",
		NVIDIA_API_KEY = "{pass:nvidia.com/juliette.lamarche.xyz@gmail.com/keys/prncss-xyz}",
		GEMINI_API_KEY = "{pass:google.com/juliette.lamarche.xyz@gmail.com/keys/nvim}",
		INCEPTION_API_KEY = "{pass:inceptionlabs.ai/prncss-xyz/key}",
		OLLAMA_API_KEY = "{pass:ollama.com/keys/prncss-xyz}",
		HF_TOKEN = "{pass:huggingface.co/juliette.lamarche.xyz@gmail.com/nvim}",
	}),
})

local agents = personal({
	{
		name = "claude",
		command = sandboxed_agent_command,
		alias = {
			deep = { model = "opus", effort = "low" },
			medium = { model = "sonnet", effort = "low" },
			fast = { model = "haiku", effort = "low" },
		},
	},
	{
		name = "codex",
		command = sandboxed_agent_command,
		alias = {
			extra = { model = "gpt-6-astra", effort = "high" },
			deep = { model = "gpt-6.1-sol", effort = "low" },
			medium = { model = "gpt-6.1-terra", effort = "low" },
			fast = { model = "gpt-6-luna", effort = "low" },
		},
	},
	{
		name = "pi",
		command = keyed_agent_command,
		alias = {
			deep = { provider = "openai-codex", model = "gpt-6.1-sol", effort = "low" },
			medium = { provider = "openai-codex", model = "gpt-6.1-terra", effort = "low" },
			fast = { provider = "openai-codex", model = "gpt-6-luna", effort = "low" },
		},
	},
	{ name = "agy", command = plain_agent_command },
	{
		name = "fx",
		command = keyed_agent_command,
		alias = {
			deep = { provider = "openai-codex", model = "gpt-6.1-sol", effort = "low" },
			medium = { provider = "openai-codex", model = "gpt-6.1-terra", effort = "low" },
			fast = { provider = "openai-codex", model = "gpt-6-luna", effort = "low" },
		},
	},
}, {
	{
		name = "claude",
		command = { env = env },
		alias = {
			extra = { model = "fable", effort = "medium" },
			deep = { model = "opus", effort = "low" },
			medium = { model = "sonnet", effort = "low" },
			fast = { model = "haiku", effort = "low" },
		},
	},
	{
		name = "codex",
		command = plain_agent_command,
		alias = {
			extra = { model = "gpt-6-astra", effort = "high" },
			deep = { model = "gpt-6.1-sol", effort = "low" },
			medium = { model = "gpt-6.1-terra", effort = "low" },
			fast = { model = "gpt-6-luna", effort = "low" },
		},
	},
})

for _, agent in ipairs(agents) do
	agent.command = vim.tbl_extend("force", agent.command, {
		env = vim.tbl_extend("force", agent.command.env, { AI_AGENT = agent.name }),
	})
end

local agent_variants = vim.tbl_map(function(agent)
	return agent.name
end, agents)

return {
	queries = {
		claude = "claude -p --model haiku --disable-slash-commands --no-session-persistence --tools=",
		codex = "codex exec --model gpt-6-luna --sandbox read-only --skip-git-repo-check --ephemeral -",
		pi = "pi -p --provider openai-codex --model gpt-6-luna --no-session --no-tools --no-extensions --no-skills --no-context-files",
		fx = "fx ask --no-save --model gpt-6-luna",
		agy = "agy --model gemini-helium-low --mode plan --sandbox --disable-slash-commands -p {prompt}",
	},
	agents = agents,
	rooter_patterns = { ".git", ".hg", ".svn" },
	on_zone = function(zone)
		require("my.theme_utils").set_zone_theme(zone)
	end,
	default_branches = { "main", "master" },
	dirs = {
		projects = dirs.projects,
		artifacts = dirs.artifacts,
	},
	min_runtime = 10000,
	max_parallel_flows = 4,
	open_files_do_not_replace_types = do_not_replace_types,
	detect_urls = true,
	browser = vim.ui.open,
	-- browser = require("my.browser").visit,
	create = require("my.create").create,
	bdelete = function(bufnr)
		Snacks.bufdelete.delete(bufnr)
	end,
	notify = function(title, message)
		notify.notify(message, { title = title })
	end,
	filter = {
		keybindings = {
			["<C-n>"] = "next",
			["<Down>"] = "next",
			["<C-p>"] = "previous",
			["<Up>"] = "previous",
			["<CR>"] = "accept",
		},
	},
	term_panel = {
		width = personal(40, 60),
		keybindings = {
			["é"] = "filter",
			["<CR>"] = "focus",
			r = "restart",
			x = "kill",
			n = "create",
			q = "close",
			h = "help",
		},
	},
	task_panel = {
		width = personal(40, 60),
		keybindings = {
			["é"] = "filter",
			c = "create",
			C = "cancel",
			m = "mergeable",
			b = "block",
			B = "unblock",
			d = "add_dependency",
			s = "update_status",
			n = "next_mode",
			p = "previous_mode",
			r = "set_root",
			["."] = "project_root",
			u = "up_root",
			["<CR>"] = "open",
			x = "delete",
			q = "close",
			h = "help",
		},
	},
	auto_panel = {
		width = personal(40, 60),
		keybindings = {
			["é"] = "filter",
			["<CR>"] = "open",
			q = "close",
			h = "help",
		},
	},
	git_status_icons = {
		ahead = "⇡",
		behind = "⇣",
		conflicted = "=",
		deleted = "✘",
		diverged = "⇕",
		modified = "!",
		renamed = "»",
		staged = "+",
		stashed = "$",
		untracked = "?",
	},
	task_commands = {
		{
			name = "fork",
			source = "task.md",
			target = "merged.txt",
			fork = "fork",
			command = { tag = "open" },
		},
		{
			name = "do",
			source = "task.md",
			target = "merged.txt",
			command = {
				tag = "agent",
				title = "{name}",
				prompt = "do this @{source}",
			},
		},
		{
			name = "do-fork",
			source = "task.md",
			target = "merged.txt",
			fork = "fork",
			command = {
				tag = "agent",
				title = "{name}",
				prompt = "do this @{source}",
			},
		},
		{
			name = "plan",
			source = "task.md",
			target = { "plan.md", "merged.txt" },
			status = { "planify" },
			variants = agent_variants,
			command = {
				tag = "agent",
				agent = "{variant}",
				title = "{name}",
				skill = "plannify",
				prompt = "@{source}",
			},
		},
		{
			name = "decompose",
			source = { "task.md", "plan.md" },
			variants = agent_variants,
			command = {
				tag = "agent",
				agent = "{variant}",
				title = "{name}",
				skill = "{step}",
				prompt = "@{source}",
			},
		},
		{
			name = "api-contract",
			source = { "task.md", "plan.md" },
			target = { "api-contract.md", "walkthrough.md", "merged.txt" },
			fork = "fork",
			variants = agent_variants,
			command = {
				tag = "agent",
				title = "{name}",
				skill = "{step}",
				prompt = "@{source}",
			},
		},
		{
			name = "info",
			target = "merged.txt",
			on_success = function(vars)
				local branch = assert(
					require("neoplane.terms.artifacts.paths").current_branch(vars.cwd),
					"Cannot determine destination branch"
				)
				vim.notify(
					string.format("Source: %s\nDestination: %s\n\n%s", vars.source_branch, branch, vars.message or ""),
					vim.log.levels.INFO,
					{ title = "Step info" }
				)
			end,
		},
		{
			name = "diff",
			target = "merged.txt",
			fork = "fork",
			on_success = function(vars)
				local path = require("neoplane.helpers.project_file").get_diff_file(vars.cwd, vars.source_branch)
				if not path then
					vim.notify("No files in the diff to open", vim.log.levels.INFO, { title = "Step diff" })
					return
				end
				if require("neoplane.helpers.file_windows").open(path) then
					require("plugins.neotree.git_status").open(vars.source_branch, vars.cwd, "show")
				end
			end,
		},
		{
			name = "rebase",
			fork = "required",
			command = {
				confirm = true,
				tag = "rebase",
				onto = "{source_branch}",
				exit_policy = "keep",
			},
		},
		{
			name = "remove-worktree",
			source = "cancellation.md",
			fork = "required",
			auto = {},
			on_success = function(vars)
				require("neoplane.helpers.confirm")("Force remove worktree " .. vars.cwd .. "?", function(confirmed)
					if confirmed then
						require("neoplane.git").remove_worktree(vars.cwd, function()
							vim.notify(
								"Removed worktree: " .. vars.cwd,
								vim.log.levels.INFO,
								{ title = "Step remove-worktree" }
							)
						end, true)
					end
				end)
			end,
		},
	},
	steps = {
		{
			name = "implementation",
			source = { "task.md", "plan.md" },
			target = { "implementation.md", "merged.txt", "cancellation.md" },
			fork = "fork",
			status = { "ready" },
			variants = agent_variants,
			command = {
				tag = "agent",
				agent = "{variant}",
				title = "{name}",
				skill = "{step}",
				prompt = "@{source}",
			},
		},
	},
	merge = {
		max_parallel = 4,
		poll_interval = 30000,
		on_success = function(vars)
			vim.notify("Merge succeeded: " .. vars.branch, vim.log.levels.INFO, { title = "Merge queue" })
		end,
	},
	tasks = {
		create_task_name = [==[
Generate a concise task description which can be used as a commit message for the task. This
can contain spaces.

Rules:
- Keep it short: 1-3 words, max 4 if necessary
- Focus on the core task/feature, not implementation details
- Non coding tasks should start with "todo "
- Coding tasks should start with conventional commits prefixes

Examples of good branch names:
- "Schedule a meeting with Amanda" → todo meeting amanda
- "Add dark mode toggle" → feat dark mode
- "Fix the search results not showing" → fix search
- "Refactor the authentication module" → refactor auth
- "Add CSV export to reports" → feat export csv
- "Shell completion is broken" → feat shell completion

Output ONLY the branch name, nothing else.

<task>{input}</task>
]==],
		default_status = "planify",
		default_mode = "present",
		blocking = {
			status = "blocked",
			unblock = { "done" },
		},
		forked = "active",
		status = {
			{ name = "maybe", modes = { "future" } },
			{ name = "later 2", modes = { "future" } },
			{ name = "later 1", modes = { "future" } },
			{ name = "later 0", modes = { "future" } },
			{ name = "explore", modes = { "future" } },
			{ name = "inbox", modes = { "present" } },
			{ name = "deferred", modes = { "present" } },
			{ name = "planify", modes = { "present" } },
			{ name = "approve", files = { "plan.md" }, modes = { "present" } },
			{ name = "todo", modes = { "present" } },
			{ name = "ready", modes = { "present" } },
			{ name = "active", modes = { "present" } },
			{ name = "hold:quota", modes = { "present" } },
			{ name = "hold:priority", modes = { "present" } },
			{ name = "review", files = { "implementation.md" }, modes = { "present" } },
			{ name = "mergeable", files = { "mergeable.txt" }, modes = { "present" } },
			{ name = "blocked", modes = { "present" } },
			{ name = "done", files = { "merged.txt" }, modes = { "past" } },
			{ name = "rejected", modes = { "past" } },
			{ name = "cancelled", files = { "cancellation.md" }, modes = { "past" } },
		},
	},
	templates = {
		"agents",
		"chezmoi",
		"git_sync",
		"make",
		"mise",
		"npm",
		"scripts",
	},
	prompts = {
		["artifacts"] = "{artifacts}/",
		["nvim message"] = "{nvim_messages}",
		["do"] = "do this: {position}",
		["explain"] = "explain this: {position}",
		["todo"] = "Implement this TODO comment: {position}",
		["Find where that thing is implemented. Answer with preferable just one file path and line citations."] = prompt_utils.sender(),
		["debrief"] = "Tell me the decisions you made during this session based on your own.",
		["anchor"] = [[We are developing the contents of an artifact file. When I ask you a question or give you an enquiry, update this file instead of answering me in the conversation. Add the bare minimum amount of text to answer the question while quoting your sources. The file is {path}.

]],
	},
	on_status = function(item)
		if item.changed then
			notify.notify(string.format("%s in %s (%s)", item.key, item.cwd, item.status))
		end
	end,
	on_working_change = function(working)
		require("neoplane.helpers.inhibit_sleep").set(working)
	end,
	middlewares = {
		"agents",
		"pass",
		"sandbox",
	},
	default_command = agents[1].name,
	commands = {
		yazi = {
			cmd = "yazi",
			exit_policy = "keep_on_error",
		},
		ddgr = {
			cmd = "ddgr",
			cwd = vim.env.HOME,
			exit_policy = "keep_on_error",
		},
		portless = {
			cmd = "portless",
			exit_policy = "keep_on_error",
		},
		["run current"] = function()
			return { cwd = vim.fn.expand("%:p:h") }
		end,
		shell = {
			exit_policy = "keep_on_error",
		},
		["home shell"] = {
			cwd = vim.env.HOME,
			exit_policy = "keep_on_error",
		},
		["projects agent"] = {
			agent = agents[1].name,
			tag = "agent",
			cwd = dirs.projects,
		},
		diff = { cmd = require("my.diff").get_cmd() },
		repl = require("my.repl").get_REPL,
		gac = { cmd = "gac" },
		["gac --retry"] = { cmd = "gac --retry" },
		gacp = { cmd = "gacp" },
		["gacp --retry"] = { cmd = "gac; --retry" },
		["git push"] = { cmd = "git push" },
		["git pull"] = { cmd = "git pull" },
		["git rebase master"] = { cmd = "git rebase master" },
		["commit ongoing work"] = {
			cmd = 'git add --all; git commit -m "changes from $(uname -n) on $(date)" --no-verify',
		},
		["commit ongoing work and push"] = {
			cmd = 'git add --all; git commit -m "changes from $(uname -n) on $(date)" --no-verify; git push',
		},
		["git-sync-all"] = personal({
			cmd = "git-sync-all",
		}),
	},
}
