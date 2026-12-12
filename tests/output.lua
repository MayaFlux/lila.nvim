vim.opt.runtimepath:prepend(vim.fn.getcwd())

local output = require("lila.output").new()
output:append("first")

assert(
	vim.wait(100, function()
		return output.buffer ~= nil
	end),
	"output append was not scheduled"
)
assert(vim.api.nvim_buf_get_lines(output.buffer, 0, -1, false)[1] == "first")

output:show()
assert(output.window and vim.api.nvim_win_is_valid(output.window))

output:hide()
assert(output.window == nil)

output:clear()
assert(vim.api.nvim_buf_get_lines(output.buffer, 0, -1, false)[1] == "")

output:append("late")
output:cleanup()
vim.wait(30)
assert(vim.fn.bufnr("lila-output") == -1, "cleanup allowed output to reappear")

print("output tests passed")
