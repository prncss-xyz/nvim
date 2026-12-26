local child = MiniTest.new_child_neovim()
local T = MiniTest.new_set({
	hooks = {
		pre_case = function()
			child.restart({ "-u", "NONE" })
			child.lua([[
				package.path = vim.fn.getcwd() .. "/lua/?.lua;" .. package.path
				calls, callbacks, completed = {}, {}, {}
				vim.system = function(args, _, cb)
					table.insert(calls, args)
					table.insert(callbacks, cb)
				end
				middleware = require("neoplane.middlewares.pass")
				function request(env)
					return middleware({ env = env, cmd = { "pi" } }, function(opts, err)
						table.insert(completed, { opts = opts, err = err })
					end)
				end
				function respond(result)
					table.remove(callbacks, 1)(vim.tbl_extend("keep", result, { code = 0, stdout = "", stderr = "" }))
				end
			]])
		end,
		post_once = child.stop,
	},
})

local function respond(result)
	child.lua("respond(...)", { result })
	child.lua([[vim.wait(0)]])
end

T["an env without pass templates goes through at once"] = function()
	assert.same({ env = { A = "{artifacts}" }, cmd = { "pi" } }, child.lua_get([[request({ A = "{artifacts}" })]]))
	assert.same({ cmd = { "pi" } }, child.lua_get([[middleware({ cmd = { "pi" } })]]))
	assert.same({}, child.lua_get("calls"))
end

T["templates become the first line of their entry"] = function()
	child.lua([[
		source = { A = "{pass:site.com/me@mail.com/keys/my key-1}", B = "Bearer {pass:z}", C = "{artifacts}" }
		request(source)
	]])
	assert.same({ { "pass", "show", "site.com/me@mail.com/keys/my key-1" } }, child.lua_get("calls"))
	respond({ stdout = "s%1cret\nuser: me\n" })
	assert.same({ "pass", "show", "z" }, child.lua_get("calls[2]"))
	assert.same({}, child.lua_get("completed"))
	respond({ stdout = "token\n" })
	assert.same(
		{ { opts = { cmd = { "pi" }, env = { A = "s%1cret", B = "Bearer token", C = "{artifacts}" } } } },
		child.lua_get("completed")
	)
	assert.same("Bearer {pass:z}", child.lua_get("source.B"))
end

T["entries are read once, also by launches that overlap"] = function()
	child.lua([[request({ A = "{pass:a}", B = "{pass:a}" }); request({ C = "{pass:a}" })]])
	respond({ stdout = "secret\n" })
	child.lua([[request({ D = "{pass:a}" })]])
	assert.same(1, child.lua_get("#calls"))
	assert.same(
		{ { A = "secret", B = "secret" }, { C = "secret" }, { D = "secret" } },
		child.lua_get("vim.tbl_map(function(result) return result.opts.env end, completed)")
	)
end

T["a failed entry stops the launch and is read again by the next one"] = function()
	child.lua([[request({ A = "{pass:a}", B = "{pass:b}" })]])
	respond({ code = 1, stderr = "Error: a is not in the password store.\n" })
	assert.same(1, child.lua_get("#calls"))
	assert.same(
		{ { err = "Could not read pass entry a: Error: a is not in the password store." } },
		child.lua_get("completed")
	)
	child.lua([[request({ A = "{pass:a}" })]])
	respond({ stdout = "\nnot the password\n" })
	assert.same("Could not read pass entry a: its first line is empty", child.lua_get("completed[2].err"))
	child.lua([[request({ A = "{pass:a}" })]])
	respond({ stdout = "secret" })
	assert.same({ A = "secret" }, child.lua_get("completed[3].opts.env"))
end

return T
