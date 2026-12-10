local child = MiniTest.new_child_neovim()
local T = MiniTest.new_set({
	hooks = {
		pre_case = function()
			child.restart({ "-u", "NONE" })
			child.lua([[
				package.path = vim.fn.getcwd() .. "/lua/?.lua;" .. package.path
				vim.env.XDG_CACHE_HOME = vim.fn.tempname()
				package.loaded["neoplane.proxy_schema"] = {
					ensure = function(_, target)
						vim.fn.mkdir(vim.fs.dirname(target), "p")
						vim.fn.writefile({ "# header", "# ---", "KEY=" }, target)
					end,
				}
				callbacks, completed, starts = {}, {}, 0
				vim.system = function(args, _, cb)
					last_args = args
					table.insert(callbacks, cb)
					return { wait = function() error("Blocking status check") end }
				end
				vim.wait = function() error("Blocking wait") end
				vim.fn.jobstart = function() starts = starts + 1; return 42 end
				vim.fn.jobwait = function() return { -1 } end
				middleware = require("neoplane.middlewares.varlock")
				function proxy_dir(key)
					return vim.fs.joinpath(vim.fn.stdpath("cache"), "neoterm", "varlock", vim.fn.sha256(key))
				end
				function session_in(dir, id)
					local cert = vim.fn.tempname()
					vim.fn.writefile({}, cert)
					return {
						id = id,
						cwd = dir,
						ownerPid = vim.fn.getpid(),
						entryPaths = { dir .. "/schema.env" },
						env = { NODE_EXTRA_CA_CERTS = cert },
					}
				end
				function make_project()
					local project = vim.fn.tempname()
					vim.fn.mkdir(project, "p")
					vim.fn.writefile({ "FOO=" }, project .. "/.env.schema")
					return project
				end
				function project_proxy_dir(project)
					return proxy_dir("/schema.env\0" .. project)
				end
				function request(cwd)
					return middleware({ varlock = "/schema.env", cwd = cwd, cmd = { "echo", "hello" } }, function(opts, err)
						table.insert(completed, { opts = opts, err = err })
					end)
				end
				function respond(sessions)
					table.remove(callbacks, 1)({ code = 0, stdout = vim.json.encode(sessions) })
				end
			]])
		end,
		post_once = child.stop,
	},
})

local function flush()
	child.lua([[vim.schedule(function() end)]])
end

local function start_session(cwd, dir, id)
	child.lua(("request(%s); respond({})"):format(cwd))
	flush()
	child.lua(('respond({ session_in(%s, "%s") })'):format(dir, id))
	flush()
end

local function request_with_stale_secrets(project)
	child.lua(([[
		vim.fn.writefile({ "FOO=1" }, %s .. "/.env.secrets")
		request(%s)
		respond({ session_in(project_proxy_dir(%s), "old") })
	]]):format(project, project, project))
	flush()
	return child.lua_get("last_args")
end

T["startup returns immediately and shares pending requests"] = function()
	child.lua([[request(); request()]])
	assert.same(1, child.lua_get("#callbacks"))
	assert.same(0, child.lua_get("#completed"))
	child.lua([[respond({})]])
	flush()
	assert.same(1, child.lua_get("starts"))
	child.lua([[respond({ session_in(proxy_dir("/schema.env"), "session") })]])
	assert.same(2, child.lua_get("#completed"))
	assert.same(
		{ "varlock", "proxy", "run", "--session", "session", "--inject", "vars", "--", "echo", "hello" },
		child.lua_get("completed[1].opts.cmd")
	)
end

T["project without an env schema keeps the agent proxy"] = function()
	child.lua([[project = vim.fn.tempname(); vim.fn.mkdir(project, "p")]])
	start_session("project", 'proxy_dir("/schema.env")', "session")
	assert.same(1, child.lua_get("starts"))
	assert.same(
		{ "varlock", "proxy", "run", "--session", "session", "--inject", "vars", "--", "echo", "hello" },
		child.lua_get("completed[1].opts.cmd")
	)
end

T["project env schema gets its own proxy importing the project"] = function()
	child.lua([[project = make_project(); request(project); respond({})]])
	flush()
	assert.same(1, child.lua_get("starts"))
	child.lua([[
		local dir = project_proxy_dir(project)
		assert(dir ~= proxy_dir("/schema.env"))
		schema = vim.fn.readfile(dir .. "/schema.env")
		respond({ session_in(dir, "project") })
	]])
	assert.same({ "# header", "# @import(" .. child.lua_get("project") .. "/)", "# ---", "KEY=" }, child.lua_get("schema"))
	assert.same("project", child.lua_get("completed[1].opts.cmd[5]"))
end

T["commands sharing a project directory share one session"] = function()
	child.lua([[project = make_project()]])
	start_session("project", "project_proxy_dir(project)", "project")
	child.lua([[request(project)]])
	assert.same(1, child.lua_get("starts"))
	assert.same(2, child.lua_get("#completed"))
	assert.same("project", child.lua_get("completed[2].opts.cmd[5]"))
end

T["changed project secrets stop the stale session and start a new one"] = function()
	child.lua([[project = make_project()]])
	start_session("project", "project_proxy_dir(project)", "old")
	assert.same({ "varlock", "proxy", "stop", "--session", "old" }, request_with_stale_secrets("project"))
	child.lua([[table.remove(callbacks, 1)({ code = 0 })]])
	flush()
	assert.same(2, child.lua_get("starts"))
end

T["failed stop of a stale session is reported without starting a proxy"] = function()
	child.lua([[project = make_project()]])
	start_session("project", "project_proxy_dir(project)", "old")
	request_with_stale_secrets("project")
	child.lua([[table.remove(callbacks, 1)({ code = 1 })]])
	assert.same(1, child.lua_get("starts"))
	assert.same("Failed to stop the stale varlock proxy for /schema.env", child.lua_get("completed[2].err"))
end

T["a proxy that fails to start keeps the old fingerprint, so the next request stops the stale session again"] = function()
	child.lua([[project = make_project()]])
	start_session("project", "project_proxy_dir(project)", "old")
	request_with_stale_secrets("project")
	child.lua([[table.remove(callbacks, 1)({ code = 0 })]])
	flush()
	child.lua([[vim.fn.jobwait = function() return { 1 } end; respond({})]])
	flush()
	local expected = "Varlock proxy did not start for /schema.env."
	assert.same(expected, child.lua_get("completed[2].err"):sub(1, #expected))
	assert.same({ "varlock", "proxy", "stop", "--session", "old" }, request_with_stale_secrets("project"))
end

T["a live session without a stored fingerprint is adopted"] = function()
	child.lua([[
		project = make_project()
		stopped = false
		vim.system = function(args, _, cb)
			stopped = stopped or args[3] == "stop"
			table.insert(callbacks, cb)
			return {}
		end
		request(project)
		respond({ session_in(project_proxy_dir(project), "live") })
	]])
	flush()
	assert.same(false, child.lua_get("stopped"))
	assert.same(0, child.lua_get("starts"))
	assert.same("live", child.lua_get("completed[1].opts.cmd[5]"))
end

T["startup failure reaches all waiting requests"] = function()
	child.lua([[vim.fn.jobstart = function() return -1 end; request(); request(); respond({})]])
	assert.same(2, child.lua_get("#completed"))
	assert.same("Failed to start the varlock proxy for /schema.env", child.lua_get("completed[1].err"))
	assert.same(child.lua_get("completed[1].err"), child.lua_get("completed[2].err"))
end

return T
