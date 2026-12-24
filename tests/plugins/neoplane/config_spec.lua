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
				package.loaded["neoplane.agent_selection"] = { default = function() return selected end }
				cmd = vim.iter(require("plugins.neoplane.config").task_commands):find(function(step)
					return step.name == "rebase"
				end).command.cmd
				function resolved_cmd()
					return vim.tbl_map(function(part)
						if type(part) == "function" then
							return part({})
						end
						return part
					end, cmd)
				end
			]])
		end,
		post_once = child.stop,
	},
})

local function cmd_for(agent)
	child.lua("selected = ...", { agent })
	return child.lua_get("resolved_cmd()")
end

local function expected(harness)
	return { "rebase-current", "--harness", harness, "{source_branch}" }
end

T["rebase passes the claude harness when claude is the default agent"] = function()
	assert.same(expected("claude"), cmd_for("claude"))
end

T["rebase passes the codex harness for any other default agent"] = function()
	assert.same(expected("codex"), cmd_for("codex"))
	assert.same(expected("codex"), cmd_for("pi"))
end

return T
