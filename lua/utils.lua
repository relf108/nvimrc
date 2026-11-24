local M = {}

-- Get buffer by name with error handling
function M.get_buf_by_name(name)
	if not name or name == "" then
		return 0
	end

	local success, bufs = pcall(vim.api.nvim_list_bufs)
	if not success then
		return 0
	end

	for _, buf in ipairs(bufs) do
		local success_name, buf_name = pcall(vim.api.nvim_buf_get_name, buf)
		if success_name and buf_name == name then
			return buf
		end
	end
	return 0
end

-- Resolve the project interpreter independently of Neovim's Python provider.
function M.python_path()
	for _, prefix in ipairs({
		os.getenv("VIRTUAL_ENV") or "",
		os.getenv("CONDA_PREFIX") or "",
		vim.fn.getcwd() .. "/.venv",
	}) do
		if prefix ~= "" then
			local python_path = prefix .. "/bin/python"
			if vim.fn.executable(python_path) == 1 then
				return python_path
			end
		end
	end

	local system_python = vim.fn.exepath("python")
	if system_python and system_python ~= "" then
		return system_python
	end

	-- Fallback
	return "python"
end

-- Nix supplies the editor interpreter even when a project venv is active.
function M.nvim_python_path()
	local python_path = os.getenv("NVIM_PYTHON_HOST_PROG")
	if python_path and python_path ~= "" and vim.fn.executable(python_path) == 1 then
		return python_path
	end
	return M.python_path()
end

-- Check if file exists with error handling
function M.file_exists(file)
	if not file or file == "" then
		return false
	end

	local success, f = pcall(io.open, file, "rb")
	if success and f then
		f:close()
		return true
	end
	return false
end

-- Command repeat utility function
function M.cmd_repeat(cmdstr)
	if not cmdstr or cmdstr == "" then
		vim.notify("No command provided to cmd-repeat", vim.log.levels.WARN)
		return
	end

	for i = 1, vim.v.count1 do
		local success = pcall(vim.cmd, cmdstr)
		if not success then
			vim.notify("Failed to execute command: " .. cmdstr, vim.log.levels.ERROR)
			break
		end
	end
end

return M
