---Configure and expose the Lila client and optional server process.
---@module 'lila'

local session_mod = require("lila.session")

local M = {}

local session = nil

local default_config = {
	address = "auto",
	auto_connect = true,
	server = {
		enabled = false,
		path = "lila_server",
		args = {},
	},
}

---Setup the plugin
---@param user_config table|nil User configuration
function M.setup(user_config)
	if vim.fn.has("nvim-0.12") ~= 1 then
		error("lila.nvim requires Neovim 0.12 or newer")
	end

	local config = vim.tbl_deep_extend("force", default_config, user_config or {})

	if session then
		session:cleanup()
	end

	session = session_mod.new(config)

	require("lila.commands").setup(session)

	local group = vim.api.nvim_create_augroup("LilaLifecycle", { clear = true })
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = function()
			if session then
				session:cleanup()
			end
		end,
	})

	if config.auto_connect then
		session:connect_client()
	end
end

---Get the global session instance
---@return Session|nil
function M.get_session()
	return session
end

---Send code through the active Lila session.
---@param code string
---@param opts table|nil
function M.send(code, opts)
	if not session then
		vim.notify("Lila: Plugin not initialized. Call require('lila').setup() first", vim.log.levels.ERROR)
		return
	end
	session:send(code, opts)
end

---Start the optional standalone TCP process.
---@param callback function|nil
function M.start_server(callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:start_server(callback)
end

---Stop the optional standalone TCP process.
---@param callback function|nil
function M.stop_server(callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:stop_server(callback)
end

---Restart the optional standalone TCP process.
---@param callback function|nil
function M.restart_server(callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:restart_server(callback)
end

---Connect to the configured endpoint or a user-selected address.
---@param target string|function|nil Address, or a callback for the configured address
---@param callback function|nil Receives success and optional error
function M.connect(target, callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end

	if type(target) == "function" then
		callback = target
		target = nil
	end

	if target then
		session:connect_host(target, callback)
	else
		session:connect_client(callback)
	end
end

---Connect using the previous host and port call form.
---@param host string
---@param port number|function|nil
---@param callback function|nil
function M.connect_host(host, port, callback)
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:connect_host(host, port, callback)
end

---Disconnect the active client connection.
function M.disconnect()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:disconnect_client()
end

---Toggle the managed process output window.
function M.toggle_server_terminal()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:toggle_server_terminal()
end

---Toggle the evaluation output window.
function M.toggle_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:toggle_output()
end

---Show the evaluation output window.
function M.show_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:show_output()
end

---Hide the evaluation output window.
function M.hide_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:hide_output()
end

---Clear the evaluation output buffer.
function M.clear_output()
	if not session then
		vim.notify("Lila: Plugin not initialized", vim.log.levels.ERROR)
		return
	end
	session:clear_output()
end

---Return the session status when setup has completed.
---@return table|nil
function M.get_status()
	if not session then
		return nil
	end
	return session:get_status()
end

return M
