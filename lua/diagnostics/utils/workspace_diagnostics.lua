local M = {}
local active
local method = "workspace/diagnostic"

-- Language specific workspace diagnostics function
local lua = require("diagnostics.lua")

local options = {
	timeout = 60000,
	triggers = {},
	checkers = { lua_ls = lua },
}

-- Default path using native workspace/diagnostics
function M.setup(config)
	options = vim.tbl_deep_extend("force", options, config or {})
end

function M.stop()
	if not active then
		return
	end
	local state = active
	active = nil
	vim.api.nvim_del_autocmd(state.autocmd)
	for _, restore in ipairs(state.restore) do
		restore()
	end
	for _, request in ipairs(state.requests) do
		if not request.done then
			request.cancel()
		end
	end
end

local function inside(path, root)
	path = vim.fs.normalize(path)
	return path == root or vim.startswith(path, root == "/" and root or root .. "/")
end

function M.run()
	local bufnr = vim.api.nvim_get_current_buf()
	local clients = vim.lsp.get_clients({ bufnr = bufnr })
	if #clients == 0 then
		vim.notify("No LSP attached to this buffer", vim.log.levels.WARN)
		return
	end
	M.stop()

	local filename = vim.api.nvim_buf_get_name(bufnr)
	local root
	for _, client in ipairs(clients) do
		local folders = vim.deepcopy(client.workspace_folders or {})
		if client.root_dir then
			folders[#folders + 1] = { uri = vim.uri_from_fname(client.root_dir) }
		end
		for _, folder in ipairs(folders) do
			local path = vim.fs.normalize(vim.uri_to_fname(folder.uri))
			if inside(filename, path) and (not root or #path > #root) then
				root = path
			end
		end
	end
	if not root then
		vim.notify("No LSP workspace root for this buffer", vim.log.levels.WARN)
		return
	end

	local state = { requests = {}, restore = {}, pulls = {}, pushes = {}, pending = 0, failed = false }
	local jobs = {}
	for _, client in ipairs(clients) do
		if options.checkers[client.name] then
			local job = { client = client, checker = options.checkers[client.name], reports = {}, encoding = "utf-16" }
			jobs[#jobs + 1] = job
			state.pulls[#state.pulls + 1] = job
			vim.notify(
				client.name .. ": checking saved project files (project exclusions still apply)",
				vim.log.levels.INFO
			)
		elseif client:supports_method(method, bufnr) then
			local function add(provider)
				local job = { client = client, identifier = provider.identifier, reports = {} }
				jobs[#jobs + 1] = job
				state.pulls[#state.pulls + 1] = job
			end
			-- Match Neovim's provider enumeration, including dynamic diagnostic registrations.
			if client._provider_foreach then
				client:_provider_foreach(method, add)
			else
				add(client.server_capabilities.diagnosticProvider or {})
			end
		else
			state.pushes[#state.pushes + 1] = client
		end
	end
	state.pending = #jobs
	active = state
	vim.fn.setqflist({}, " ", { title = "Workspace diagnostics", items = {} })
	state.qfid = vim.fn.getqflist({ id = 0 }).id

	local function update()
		if active ~= state then
			return
		end
		-- Never overwrite another command's quickfix list or steal focus on live updates.
		if vim.fn.getqflist({ id = 0 }).id ~= state.qfid then
			M.stop()
			return
		end
		local items = {}
		for _, client in ipairs(state.pushes) do
			local namespace = vim.lsp.diagnostic.get_namespace(client.id, false)
			local diagnostics = {}
			for _, diagnostic in ipairs(vim.diagnostic.get(nil, { namespace = namespace })) do
				if inside(vim.api.nvim_buf_get_name(diagnostic.bufnr), root) then
					diagnostics[#diagnostics + 1] = diagnostic
				end
			end
			for _, item in ipairs(vim.diagnostic.toqflist(diagnostics)) do
				item.text = "[" .. client.name .. "; cached/live] " .. item.text
				items[#items + 1] = item
			end
		end
		for _, job in ipairs(state.pulls) do
			for _, report in pairs(job.reports) do
				vim.list_extend(items, report)
			end
		end
		table.sort(items, function(a, b)
			local af = a.filename or vim.api.nvim_buf_get_name(a.bufnr)
			local bf = b.filename or vim.api.nvim_buf_get_name(b.bufnr)
			if af ~= bf then
				return af < bf
			end
			if a.lnum ~= b.lnum then
				return a.lnum < b.lnum
			end
			return a.col < b.col
		end)
		local status = {}
		if state.pending > 0 then
			status[#status + 1] = "pull running"
		end
		if #state.pushes > 0 then
			status[#status + 1] = "push cached/live; completion unknown"
		end
		if state.failed then
			status[#status + 1] = "incomplete"
		end
		vim.fn.setqflist({}, "r", {
			id = state.qfid,
			title = "Workspace diagnostics: "
				.. root
				.. (#status > 0 and " (" .. table.concat(status, "; ") .. ")" or ""),
			items = items,
		})
	end

	state.autocmd = vim.api.nvim_create_autocmd("DiagnosticChanged", {
		callback = function()
			vim.schedule(update)
		end,
	})
	update()
	vim.cmd("copen")

	for _, client in ipairs(state.pushes) do
		local trigger = options.triggers[client.name]
		if trigger then
			local ok, err = pcall(trigger, client, bufnr)
			if not ok then
				state.failed = true
				vim.notify(client.name .. ": " .. tostring(err), vim.log.levels.WARN)
			end
		else
			vim.notify(
				client.name .. ": collecting published diagnostics; no workspace trigger configured",
				vim.log.levels.WARN
			)
		end
	end

	local progress = {}
	for index, job in ipairs(jobs) do
		local client = job.client
		local token = "nvim-workspace-diagnostics-" .. state.qfid .. "-" .. index
		local function accept(result)
			for _, report in ipairs(result.items or {}) do
				if report.kind == "full" and inside(vim.uri_to_fname(report.uri), root) then
					local locations = {}
					for _, diagnostic in ipairs(report.items) do
						locations[#locations + 1] =
							{ uri = report.uri, range = diagnostic.range, diagnostic = diagnostic }
					end
					local items = vim.lsp.util.locations_to_items(locations, job.encoding or client.offset_encoding)
					for _, item in ipairs(items) do
						local diagnostic = item.user_data.diagnostic
						item.text = "[" .. client.name .. "] " .. diagnostic.message
						item.type = ({ "E", "W", "I", "N" })[diagnostic.severity or 1]
					end
					job.reports[report.uri] = items
				elseif report.kind ~= "full" then
					state.failed = true
				end
			end
			update()
		end
		if not job.checker and not progress[client.id] then
			local handlers = client.handlers
			local original = handlers["$/progress"]
			local fallback = original or vim.lsp.handlers["$/progress"]
			local tokens = {}
			local wrapper = function(err, result, ctx, config)
				if active == state and result and tokens[result.token] then
					tokens[result.token](result.value)
				elseif fallback then
					return fallback(err, result, ctx, config)
				end
			end
			handlers["$/progress"] = wrapper
			state.restore[#state.restore + 1] = function()
				if handlers["$/progress"] == wrapper then
					handlers["$/progress"] = original
				end
			end
			progress[client.id] = tokens
		end
		local request = { client = client, done = false }
		if not job.checker then
			progress[client.id][token] = function(result)
				if not request.done then
					accept(result)
				end
			end
		end
		local function complete(err, result)
			if active ~= state or request.done then
				return
			end
			request.done = true
			state.pending = state.pending - 1
			if err or not result then
				state.failed = true
				vim.notify(
					client.name .. ": " .. (err and err.message or "No diagnostic response"),
					vim.log.levels.WARN
				)
			else
				accept(result)
			end
			update()
		end
		local ok, id
		if job.checker then
			ok, id = pcall(job.checker, client, root, complete)
			request.cancel = function()
				id:kill(15)
			end
		else
			ok, id = client:request(method, {
				identifier = job.identifier,
				previousResultIds = {},
				partialResultToken = token,
			}, complete, bufnr)
			request.cancel = function()
				client:cancel_request(id)
			end
		end
		if ok then
			request.id = id
			state.requests[#state.requests + 1] = request
		else
			complete({ message = job.checker and tostring(id) or "Could not send workspace diagnostic request" })
		end
	end
	update()
	vim.defer_fn(function()
		if active ~= state or state.pending == 0 then
			return
		end
		state.failed = true
		state.pending = 0
		for _, request in ipairs(state.requests) do
			if not request.done then
				request.done = true
				request.cancel()
			end
		end
		update()
		vim.notify(
			"Workspace pull stopped waiting; results may be incomplete (server may use long polling)",
			vim.log.levels.WARN
		)
	end, options.timeout)
end

vim.keymap.set("n", "<leader>dd", vim.diagnostic.setloclist)
vim.keymap.set("n", "<leader>dw", M.run, { desc = "Request workspace diagnostics" })

return M
