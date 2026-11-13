return function(client, root, complete)
	local directory = vim.fn.tempname()
	vim.fn.mkdir(directory, "p")
	local command = client.config and client.config.cmd or { "lua-language-server" }
	assert(type(command) == "table", "LuaLS checker requires a command list in client.config.cmd")
	command = vim.deepcopy(command)
	-- Prefer project configuration. Mirror editor settings only when no project config exists.
	local settings = client.settings or (client.config and client.config.settings) or {}
	local has_configpath = false
	for _, argument in ipairs(command) do
		if argument:match("^%-%-configpath") then
			has_configpath = true
		end
	end
	if
		not has_configpath
		and not vim.uv.fs_stat(root .. "/.luarc.json")
		and not vim.uv.fs_stat(root .. "/.luarc.jsonc")
	then
		local config = directory .. "/config.json"
		vim.fn.writefile({ vim.json.encode(settings.Lua or {}) }, config)
		command[#command + 1] = "--configpath=" .. config
	end
	vim.list_extend(command, {
		"--check=" .. root,
		"--checklevel=Hint",
		"--check_format=json",
		"--logpath=" .. directory,
	})
	return vim.system(command, { cwd = root, text = true }, function(result)
		vim.schedule(function()
			local ok, report = pcall(function()
				assert(result.code == 0 or result.code == 1, result.stderr or "LuaLS checker failed")
				local decoded = vim.json.decode(table.concat(vim.fn.readfile(directory .. "/check.json"), "\n"))
				local items = {}
				for uri, diagnostics in pairs(decoded) do
					items[#items + 1] = { uri = uri, kind = "full", items = diagnostics }
				end
				return { items = items }
			end)
			-- Delete only this invocation's private checker output, never project files.
			vim.fn.delete(directory, "rf")
			if ok then
				complete(nil, report)
			else
				complete({ message = "LuaLS project check failed: " .. tostring(report) })
			end
		end)
	end)
end
