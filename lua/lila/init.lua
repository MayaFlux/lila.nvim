local session_mod = require("lila.session")

local M = {}

local session = nil

local default_config = {
	host = "127.0.0.1",
	port = 9090,
	session_id = nil,
	auto_start_server = true,
	auto_connect = true,
	server_path = "lila_server",
	server_args = { "-l", "INFO" },
}

---Setup the plugin
---@param user_config table|nil User configuration
function M.setup(user_config)
	local config = vim.tbl_deep_extend("force", default_config, user_config or {})

	session = session_mod.new(config)

	require("lila.commands").setup(session)

	require("lila.commands").setup_keymaps()

	vim.api.nvim_create_autocmd("VimLeavePre", {
		callback = function()
			if session then
				session:cleanup()
			end
		end,
	})
end

---Get the global session instance
---@return Session|nil
function M.get_session()
	return session
end

-- Export commonly used functions for direct access
function M.send(code, opts)
	if not session then
		vim.notify("Lila: Plugin not initialized. Call require('lila').setup() first", vim.log.levels.ERROR)
		return
	end
	session:send(code, opts)
end

function M.start_server(callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:start_server(callback)
end

function M.stop_server(callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:stop_server(callback)
end

function M.restart_server(callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:restart_server(callback)
end

function M.connect(callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:connect_client(callback)
end

function M.connect_host(host, port, callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:connect_host(host, port, callback)
end

function M.disconnect()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:disconnect_client()
end

function M.toggle_server_terminal()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:toggle_server_terminal()
end

function M.toggle_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:toggle_output()
end

function M.show_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:show_output()
end

function M.hide_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:hide_output()
end

function M.clear_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:clear_output()
end

function M.get_status()
	if not session then
		return nil
	end
	return session:get_status()
end

return M
