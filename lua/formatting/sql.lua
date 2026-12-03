local utils = require("utils")

return function(buf_name)
	local has_extension = buf_name:match("%.sql$") or buf_name:match("%.plsql$") or buf_name:match("%.mysql$")
	local name = has_extension and buf_name or buf_name .. ".sql"
	local command = { "sqlfluff", "format", name, "--dialect", "postgres", "-q" }
	if utils.file_exists("./pyproject.toml") then
		vim.list_extend(command, { "--config", "./pyproject.toml" })
	end
	if has_extension then
		return { command }
	end

	assert(vim.uv.fs_copyfile(buf_name, name, { excl = true }))
	return { command }, function(success)
		if success then
			local renamed, err = vim.uv.fs_rename(name, buf_name)
			if renamed then
				return
			end
			vim.uv.fs_unlink(name)
			error(err)
		end
		assert(vim.uv.fs_unlink(name))
	end
end
