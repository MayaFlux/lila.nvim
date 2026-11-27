vim.opt.runtimepath:prepend(vim.fn.getcwd())

local plugin = require("lila")
local commands = require("lila.commands")
local original_keymaps = commands.setup_keymaps
local keymap_calls = 0
commands.setup_keymaps = function(...)
	keymap_calls = keymap_calls + 1
	return original_keymaps(...)
end

plugin.setup({ auto_connect = false })

local status = plugin.get_status()
assert(status.address == "auto", "default address must be local")
assert(status.server.enabled == false, "standalone TCP server must be disabled")
assert(plugin.get_session().config.address == "auto")
assert(plugin.get_session().config.server.enabled == false)
assert(keymap_calls == 1, "setup should install keymaps once")

plugin.setup({ auto_connect = false })
assert(plugin.get_status().address == "auto", "repeated setup should remain valid")

assert(vim.fn.exists(":LilaConnect") == 2)
assert(vim.fn.exists(":LilaStatus") == 2)

local missing_address
if vim.uv.os_uname().sysname == "Windows_NT" then
	missing_address = "pipe:lila-nvim-missing"
else
	missing_address = "unix:/tmp/lila-nvim-missing.sock"
end

plugin.connect(missing_address)
assert(plugin.get_status().address == missing_address, "public connect must accept an address")

plugin.get_session():cleanup()
print("plugin tests passed")
