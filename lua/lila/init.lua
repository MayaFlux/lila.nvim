local lila = {}

local config = {
	host = "127.0.0.1",
	port = 9090,
	session_id = nil,
	auto_start_server = true,
	server_path = "/home/ranjith/Workspaces/cpp/Projects/MayaFlux/build/lila_server",
	server_args = { "-v", "-l", "INFO" },
	notification_timeout = 3000,
}

function lila.setup(user_config)
	config = vim.tbl_deep_extend("force", config, user_config or {})
	require("lila.connection").setup(config)
	require("lila.commands").setup()
	require("lila.commands").default_keymaps()
end

return lila
