local child = MiniTest.new_child_neovim()
local T = MiniTest.new_set({
	hooks = {
		pre_case = function()
			child.restart({ "-u", "NONE" })
			child.lua([[
				package.path = vim.fn.getcwd() .. "/lua/?.lua;" .. vim.fn.getcwd() .. "/lua/?/init.lua;" .. package.path
				package.loaded["neoplane.helpers.prompt"] = { sender = function() end }
				package.loaded["my.diff"] = { get_cmd = function() end }
				package.loaded["my.repl"] = {}
				config = require("plugins.neoplane.config")
				rebase = vim.iter(config.task_commands):find(function(step)
					return step.name == "rebase"
				end)
			]])
		end,
		post_once = child.stop,
	},
})

T["rebase uses the built-in task workflow after confirmation"] = function()
	assert.same("required", child.lua_get("rebase.fork"))
	assert.same({
		confirm = true,
		tag = "rebase",
		onto = "{source_branch}",
		exit_policy = "keep",
	}, child.lua_get("rebase.command"))
end

T["cancellation uses safe cleanup for the checkout prepared by the step"] = function()
	child.lua([[
		local step = vim.iter(config.task_commands):find(function(command) return command.name == "remove-worktree" end)
		assert(step.source == "cancellation.md" and step.fork == "required" and vim.deep_equal(step.auto, {}))
		local notices, success = {}, nil
		vim.notify = function(message) table.insert(notices, message) end
		package.loaded["neoplane.helpers.confirm"] = function() error("Unexpected confirmation") end
		package.loaded["neoplane.git"] = {
			remove_clean_worktree = function(path, on_success)
				assert(path == "/projects/project/task-branch", path)
				success = on_success
			end,
		}
		step.on_success({ cwd = "/projects/project/task-branch", source = '"/artifacts/project/cancellation.md"' })
		assert(success and #notices == 0)
		success("/real/projects/project/task-branch")
		assert(vim.deep_equal(notices, { "Removed worktree: /real/projects/project/task-branch" }))
	]])
end

T["the built-in merge queue retains the configured limits and callback"] = function()
	assert.same(
		{ 4, 30000, "function" },
		child.lua_get("{ config.merge.max_parallel, config.merge.poll_interval, type(config.merge.on_success) }")
	)
	assert.same(vim.NIL, child.lua_get("config.merge.cmd"))
end

T["every agent command identifies its agent"] = function()
	for _, personal in ipairs({ true, false }) do
		child.lua(
			[[
				local personal = ...
				package.loaded["my.conds"] = {
					personal = function(yes, no)
						if personal then
							return yes
						end
						return no
					end,
				}
				package.loaded["plugins.neoplane.config"] = nil
				agents = require("plugins.neoplane.config").agents
			]],
			{ personal }
		)
		local agents = child.lua_get("agents")
		assert(#agents > 0)
		for _, agent in ipairs(agents) do
			assert.same(agent.name, agent.command.env.AI_AGENT)
		end
	end
end

return T
