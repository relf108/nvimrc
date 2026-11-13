require("ui.catppuccin")
require("ui.nvim-web-devicons")
require("ui.highlight-yank")
require("ui.notify")
require("ui.noice")
require("ui.lualine")

vim.keymap.set("n", "<leader>sn", function()
	vim.opt.relativenumber = true
	vim.opt.number = true
end)
