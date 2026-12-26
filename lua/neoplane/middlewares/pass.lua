local PATTERN = "{pass:([^{}]+)}"

local secrets = {}
local pending = {}

local function lookup(entry, callback)
	if secrets[entry] then
		callback(secrets[entry])
		return
	end
	if pending[entry] then
		table.insert(pending[entry], callback)
		return
	end
	local function finish(result)
		local secret = result.code == 0 and result.stdout:match("^[^\r\n]+") or nil
		local err
		if secret then
			secrets[entry] = secret
		else
			local reason = result.code == 0 and "its first line is empty" or vim.trim(result.stderr)
			err = string.format("Could not read pass entry %s: %s", entry, reason)
		end
		local callbacks = pending[entry]
		pending[entry] = nil
		for _, cb in ipairs(callbacks) do
			cb(secret, err)
		end
	end
	vim.system({ "pass", "show", entry }, { text = true }, vim.schedule_wrap(finish))
	pending[entry] = { callback }
end

local function entries_of(env)
	local entries = {}
	for _, value in pairs(env) do
		for entry in value:gmatch(PATTERN) do
			entries[entry] = true
		end
	end
	return vim.tbl_keys(entries)
end

return function(opts, callback)
	local entries = entries_of(opts.env or {})
	if #entries == 0 then
		return opts
	end
	table.sort(entries)
	local function resolve(index)
		if entries[index] then
			lookup(entries[index], function(_, err)
				if err then
					callback(nil, err)
				else
					resolve(index + 1)
				end
			end)
			return
		end
		local env = vim.tbl_map(function(value)
			return (value:gsub(PATTERN, secrets))
		end, opts.env)
		callback(vim.tbl_extend("force", opts, { env = env }))
	end
	resolve(1)
end
