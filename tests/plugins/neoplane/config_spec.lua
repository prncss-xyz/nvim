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

T["the built-in merge queue retains the configured limits and callback"] = function()
	assert.same(
		{ 4, 30000, "function" },
		child.lua_get("{ config.merge.max_parallel, config.merge.poll_interval, type(config.merge.on_success) }")
	)
	assert.same(vim.NIL, child.lua_get("config.merge.cmd"))
end

return T
