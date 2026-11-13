vim.keymap.set("n", "<leader>f", function()
	require("formatting.utils.format")()
end, { noremap = true })
