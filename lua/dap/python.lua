return {
	type = "executable",
	command = require("utils").nvim_python_path(),
	args = { "-m", "debugpy.adapter" },
	enrich_config = function(config, on_config)
		if not config.pythonPath and not config.python then
			config = vim.deepcopy(config)
			config.pythonPath = require("utils").python_path()
		end
		on_config(config)
	end,
}
