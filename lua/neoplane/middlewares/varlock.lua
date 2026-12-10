local proxies = {}

local function read(path)
	local file = io.open(path, "rb")
	if not file then
		return ""
	end
	local content = file:read("*a")
	file:close()
	return content
end

local function write_atomically(path, lines)
	local temporary = path .. "." .. vim.fn.getpid() .. ".tmp"
	vim.fn.writefile(lines, temporary)
	vim.uv.fs_chmod(temporary, 384)
	assert(vim.uv.fs_rename(temporary, path), "Could not write Varlock proxy file: " .. path)
end

local function project_dir_for(cwd)
	if cwd == nil then
		return nil
	end
	local dir = vim.fs.abspath(cwd):gsub("/+$", "")
	if vim.uv.fs_stat(dir .. "/.env.schema") then
		return dir
	end
	return nil
end

local function proxy_for(source_schema, project_dir)
	local key = project_dir and (source_schema .. "\0" .. project_dir) or source_schema
	local proxy_dir = vim.fs.joinpath(vim.fn.stdpath("cache"), "neoterm", "varlock", vim.fn.sha256(key))
	return {
		source_schema = source_schema,
		project_dir = project_dir,
		proxy_dir = proxy_dir,
		proxy_schema = vim.fs.joinpath(proxy_dir, vim.fs.basename(source_schema)),
		fingerprint_file = vim.fs.joinpath(proxy_dir, "fingerprint"),
	}
end

local function write_proxy_schema(proxy)
	local schema = require("neoplane.proxy_schema")
	if not proxy.project_dir then
		schema.ensure(proxy.source_schema, proxy.proxy_schema)
		return
	end
	local base = proxy.proxy_schema .. ".base"
	schema.ensure(proxy.source_schema, base)
	local lines = vim.fn.readfile(base)
	local divider = vim.fn.index(lines, "# ---")
	assert(divider >= 0, "Varlock schema has no header divider: " .. proxy.source_schema)
	table.insert(lines, divider + 1, "# @import(" .. proxy.project_dir .. "/)")
	if vim.fn.filereadable(proxy.proxy_schema) == 1 and vim.deep_equal(vim.fn.readfile(proxy.proxy_schema), lines) then
		return
	end
	write_atomically(proxy.proxy_schema, lines)
end

local function fingerprint(proxy)
	local parts = { read(proxy.proxy_schema) }
	if proxy.project_dir then
		table.insert(parts, read(proxy.project_dir .. "/.env.schema"))
		table.insert(parts, read(proxy.project_dir .. "/.env.secrets"))
	end
	return vim.fn.sha256(table.concat(parts, "\0"))
end

local function session_alive(session)
	local cert = session.env and session.env.NODE_EXTRA_CA_CERTS
	return type(session.ownerPid) == "number"
		and vim.uv.kill(session.ownerPid, 0) ~= nil
		and cert ~= nil
		and vim.uv.fs_stat(cert) ~= nil
end

local function find_proxy_session(proxy, ignored_id, callback)
	vim.system(
		{ "varlock", "proxy", "status", "--format", "json" },
		{ text = true },
		vim.schedule_wrap(function(result)
			local ok, sessions = pcall(vim.json.decode, result.stdout or "")
			if result.code == 0 and ok and type(sessions) == "table" then
				for _, session in ipairs(sessions) do
					if
						session.id ~= ignored_id
						and session.cwd == proxy.proxy_dir
						and vim.tbl_contains(session.entryPaths or {}, proxy.proxy_schema)
					then
						callback(session)
						return
					end
				end
			end
			callback(nil)
		end)
	)
end

local function ensure_proxy(source_schema, project_dir, callback)
	local candidate = proxy_for(source_schema, project_dir)
	local proxy = proxies[candidate.proxy_dir]
	if not proxy then
		proxy = candidate
		proxies[proxy.proxy_dir] = proxy
	end
	if proxy.pending then
		table.insert(proxy.pending, callback)
		return
	end
	vim.fn.mkdir(proxy.proxy_dir, "p", 448)
	write_proxy_schema(proxy)
	local current = fingerprint(proxy)
	local stored = vim.trim(read(proxy.fingerprint_file))
	local freshness = stored == "" and "missing" or stored == current and "current" or "stale"
	if proxy.session and freshness == "current" and session_alive(proxy.session) then
		callback(proxy.session)
		return
	end
	proxy.session = nil
	proxy.pending = { callback }
	local function finish(session, err)
		proxy.session = session
		local pending = proxy.pending
		proxy.pending = nil
		for _, cb in ipairs(pending) do
			cb(session, err)
		end
	end
	local stale_id
	local function failed()
		local output = table.concat(proxy.output or {}, "\n")
		if output:find("GPG decryption failed", 1, true) then
			finish(
				nil,
				"Varlock could not decrypt the secrets in "
					.. source_schema
					.. ". Check that your GPG key and agent are available, then retry."
					.. " Run `gpg --list-secret-keys` and `gpgconf --launch gpg-agent` if needed."
			)
		else
			finish(
				nil,
				"Varlock proxy did not start for "
					.. source_schema
					.. ". Run `varlock proxy start --path "
					.. proxy.proxy_schema
					.. "` for details."
			)
		end
	end
	local function confirm(session)
		vim.fn.writefile({ current }, proxy.fingerprint_file)
		finish(session)
	end
	local function start()
		local running = proxy.job ~= nil and vim.fn.jobwait({ proxy.job }, 0)[1] == -1
		if running and freshness == "stale" then
			vim.fn.jobstop(proxy.job)
		end
		if not running or freshness == "stale" then
			proxy.output = {}
			local function capture(_, lines)
				vim.list_extend(proxy.output, lines)
			end
			proxy.job = vim.fn.jobstart({ "varlock", "proxy", "start", "--path", proxy.proxy_schema }, {
				cwd = proxy.proxy_dir,
				on_stdout = capture,
				on_stderr = capture,
			})
			if proxy.job <= 0 then
				finish(nil, "Failed to start the varlock proxy for " .. source_schema)
				return
			end
		end
		local deadline = vim.uv.hrtime() + 10000 * 1000000
		local function poll()
			find_proxy_session(proxy, stale_id, function(found)
				if found then
					confirm(found)
				elseif vim.uv.hrtime() >= deadline or vim.fn.jobwait({ proxy.job }, 0)[1] ~= -1 then
					failed()
				else
					vim.defer_fn(poll, 100)
				end
			end)
		end
		poll()
	end
	find_proxy_session(proxy, nil, function(session)
		if session and freshness ~= "stale" then
			confirm(session)
		elseif session then
			stale_id = session.id
			vim.system(
				{ "varlock", "proxy", "stop", "--session", session.id },
				{},
				vim.schedule_wrap(function(result)
					if result.code ~= 0 then
						finish(nil, "Failed to stop the stale varlock proxy for " .. source_schema)
					else
						start()
					end
				end)
			)
		else
			start()
		end
	end)
end

vim.api.nvim_create_autocmd("ExitPre", {
	callback = function()
		for _, proxy in pairs(proxies) do
			if proxy.job and vim.fn.jobwait({ proxy.job }, 0)[1] == -1 then
				vim.fn.jobstop(proxy.job)
			end
		end
	end,
})

local function command(cmd)
	if cmd == nil then
		return { vim.o.shell }
	end
	if vim.islist(cmd) then
		return cmd
	end
	return { vim.o.shell, vim.o.shellcmdflag, cmd }
end

local function bind_certificate(cmd, cert_file)
	if cmd[1] ~= "bwrap" then
		return
	end
	local cert_dir = vim.fs.dirname(cert_file)
	for i, arg in ipairs(cmd) do
		if arg == "--" then
			-- bwrap replaces /tmp, where the proxy keeps its CA certificate.
			local bind = { "--dir", cert_dir, "--ro-bind", cert_dir, cert_dir }
			for j = #bind, 1, -1 do
				table.insert(cmd, i, bind[j])
			end
			return
		end
	end
	error("Sandbox command has no separator")
end

return function(opts, callback)
	if opts.varlock == nil or opts.varlock == false then
		return opts
	end
	assert(type(opts.varlock) == "string" and opts.varlock ~= "", "varlock must be a schema path")
	assert(type(callback) == "function", "Varlock middleware requires a continuation")
	ensure_proxy(vim.fs.abspath(opts.varlock), project_dir_for(opts.cwd), function(session, err)
		if err then
			callback(nil, err)
			return
		end
		local ok, result = pcall(function()
			local inner_cmd = command(opts.cmd)
			local cert_file =
				assert(session.env and session.env.NODE_EXTRA_CA_CERTS, "Varlock proxy has no CA certificate")
			bind_certificate(inner_cmd, cert_file)
			local cmd = { "varlock", "proxy", "run", "--session", session.id, "--inject", "vars", "--" }
			vim.list_extend(cmd, inner_cmd)
			opts.cmd = cmd
			opts.varlock = nil
			return opts
		end)
		if ok then
			callback(result)
		else
			callback(nil, result)
		end
	end)
end
