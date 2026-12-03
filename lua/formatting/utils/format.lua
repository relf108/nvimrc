local sql = require("formatting.sql")
local lua = require("formatting.lua")
local markdown = require("formatting.markdown")
local python = require("formatting.python")
local bash = require("formatting.bash")
local yaml = require("formatting.yaml")
local nix = require("formatting.nix")
local xml = require("formatting.xml")
local toml = require("formatting.toml")

local format_overrides = {
	sql = sql,
	plsql = sql,
	mysql = sql,
	lua = lua,
	md = markdown,
	markdown = markdown,
	bash = bash,
	sh = bash,
	yaml = yaml,
	yml = yaml,
	nix = nix,
	xml = xml,
	toml = toml,
}

local running = {}

local function format_lsp(buf, failure)
	if not vim.api.nvim_buf_is_loaded(buf) then
		return
	end
	if failure then
		vim.notify("Formatter override failed. Using LSP formatting.\n" .. failure, vim.log.levels.WARN)
	end
	local ok, err = pcall(vim.api.nvim_buf_call, buf, function()
		vim.lsp.buf.format({ bufnr = buf, async = true })
	end)
	if not ok then
		vim.notify("Failed to run LSP formatting.\n" .. err, vim.log.levels.WARN)
	end
end

local function get_override(filetype, buf_name)
	if filetype == "python" or filetype == "py" then
		local work_dir = vim.g.work_dir
		if work_dir and work_dir ~= "" and buf_name ~= "" then
			if
				vim.fs.relpath(work_dir, buf_name) or vim.fs.relpath(vim.fn.resolve(work_dir), vim.fn.resolve(buf_name))
			then
				return python
			end
		end
	end
	return format_overrides[filetype]
end

return function()
	local buf = vim.api.nvim_get_current_buf()
	if running[buf] then
		return
	end

	local buf_name = vim.api.nvim_buf_get_name(buf)
	local filetype = vim.bo[buf].filetype
	local override = get_override(filetype, buf_name)
	if not override or buf_name == "" or vim.bo[buf].buftype ~= "" then
		format_lsp(buf)
		return
	end

	running[buf] = true
	local saved, save_err = pcall(vim.cmd, "silent write!")
	if not saved then
		running[buf] = nil
		format_lsp(buf, save_err)
		return
	end
	if not vim.api.nvim_buf_is_loaded(buf) or vim.api.nvim_buf_get_name(buf) ~= buf_name then
		running[buf] = nil
		return
	end

	local cwd = vim.fn.getcwd()
	local prepared, commands, cleanup = pcall(override, buf_name)
	if not prepared then
		running[buf] = nil
		format_lsp(buf, commands)
		return
	end

	local readonly = vim.bo[buf].readonly
	vim.bo[buf].readonly = true

	local function finish(failure)
		if cleanup then
			local ok, err = pcall(cleanup, failure == nil)
			if not ok then
				failure = failure and (failure .. "\n" .. err) or err
			end
		end
		running[buf] = nil
		if not vim.api.nvim_buf_is_valid(buf) then
			return
		end
		vim.bo[buf].readonly = readonly
		if not vim.api.nvim_buf_is_loaded(buf) or vim.api.nvim_buf_get_name(buf) ~= buf_name then
			return
		end
		local checked, check_err = pcall(vim.cmd.checktime, { args = { tostring(buf) } })
		if failure or not checked then
			format_lsp(buf, failure or check_err)
		else
			vim.notify("Formatted " .. filetype .. " file.")
		end
	end

	local function run(index)
		local command = commands[index]
		if not command then
			finish()
			return
		end

		local started, err = pcall(
			vim.system,
			command,
			{ cwd = cwd },
			vim.schedule_wrap(function(result)
				if result.code ~= 0 or result.signal ~= 0 then
					finish(("%s exited with code %d and signal %d."):format(command[1], result.code, result.signal))
				else
					run(index + 1)
				end
			end)
		)
		if not started then
			finish(command[1] .. ": " .. err)
		end
	end

	run(1)
end
