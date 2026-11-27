vim.opt.runtimepath:prepend(vim.fn.getcwd())

local commands = require("lila.commands")
local chosen
local original_notify = vim.notify
local notification
vim.notify = function(message)
	notification = message
end

local session = {
	connect_host = function(_, target)
		chosen = target
	end,
	connect_client = function()
		chosen = "configured"
	end,
	start_server = function(_, callback)
		callback(false, "Standalone server is disabled")
	end,
}

commands.setup(session)
vim.api.nvim_cmd({ cmd = "LilaConnect", args = { "tcp:127.0.0.1:9090" } }, {})
assert(chosen == "tcp:127.0.0.1:9090", "command argument was ignored")

vim.api.nvim_cmd({ cmd = "LilaConnect" }, {})
assert(chosen == "configured", "bare connect should use configured address")

vim.api.nvim_cmd({ cmd = "LilaStartServer" }, {})
assert(notification == "Lila: Standalone server is disabled", "disabled server control was silent")

vim.notify = original_notify

print("commands tests passed")
