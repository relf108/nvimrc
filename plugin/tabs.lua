local utils_status, utils = pcall(require, "utils")
local cmdrepeat = utils_status and utils.cmd_repeat or function() end

-- Tab management
vim.keymap.set("n", "tt", ":tabnew<cr>")
vim.keymap.set("n", "td", ":tabclose<cr>")
vim.keymap.set("n", "tk", function()
	return cmdrepeat(":tabnext")
end)
vim.keymap.set("n", "tj", function()
	return cmdrepeat(":tabprevious")
end)
vim.keymap.set("n", "th", ":tabfirst<cr>")
vim.keymap.set("n", "tl", ":tablast<cr>")
