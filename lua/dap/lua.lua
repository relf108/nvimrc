return function(callback)
	local profile = "/etc/profiles/per-user/" .. vim.uv.os_get_passwd().username
	local paths = vim.fn.systemlist({ "nix-store", "--query", "--requisites", profile })
	if vim.v.shell_error ~= 0 then
		vim.notify("Cannot query Nix profile " .. profile .. ":\n" .. table.concat(paths, "\n"), vim.log.levels.ERROR)
		return
	end

	for _, path in ipairs(paths) do
		if path:find("-vscode-extension-tomblind-local-lua-debugger-vscode-", 1, true) then
			local extension = path .. "/share/vscode/extensions/tomblind.local-lua-debugger-vscode"
			local adapter = extension .. "/extension/debugAdapter.js"
			if vim.fn.filereadable(adapter) == 1 then
				callback({
					type = "executable",
					command = "node",
					args = { adapter },
					enrich_config = function(config, on_config)
						config = vim.deepcopy(config)
						config.extensionPath = extension
						config.workspacePath = config.workspacePath or vim.fn.getcwd()
						config.cwd = config.cwd or config.workspacePath
						on_config(config)
					end,
				})
				return
			end
		end
	end

	vim.notify("Local Lua Debugger is missing from " .. profile, vim.log.levels.ERROR)
end
