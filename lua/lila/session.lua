local server_mod = require("lila.server")
local client_mod = require("lila.client")
local notify = vim.notify

local M = {}

---@class Session
---@field server Server Server instance
---@field client Client Client instance
---@field config table Session configuration
---@field auto_connect boolean Whether to auto-connect client when server is ready
local Session = {}
Session.__index = Session

---Create new session
---@param config table Configuration {host, port, server_path, server_args, session_id, auto_start_server, auto_connect}
---@return Session
function M.new(config)
	config = config or {}

	local session_id = config.session_id or tostring(vim.uv.now())

	local self = setmetatable({
		server = nil,
		client = nil,
		config = config,
		auto_connect = config.auto_connect ~= false, -- Default true
	}, Session)

	-- Create server instance
	self.server = server_mod.new({
		server_path = config.server_path or "lila_server",
		server_args = config.server_args or {},
		on_ready = function()
			if self.auto_connect then
				vim.defer_fn(function()
					self:connect_client()
				end, 100)
			end
		end,
		on_exit = function(exit_code)
			if exit_code ~= 0 and self.client then
				self.client:disconnect()
			end
		end,
	})

	-- Create client instance
	self.client = client_mod.new({
		host = config.host or "127.0.0.1",
		port = config.port or 9090,
		session_id = session_id,
	})

	return self
end

---Start server
---@param callback function|nil Called with (success: boolean, err: string|nil)
function Session:start_server(callback)
	self.server:start(callback)
end

---Stop server
---@param callback function|nil Called when stopped
function Session:stop_server(callback)
	-- Disconnect client first
	if self.client:is_connected() then
		self.client:disconnect()
	end

	self.server:stop(callback)
end

---Restart server
---@param callback function|nil Called with (success: boolean, err: string|nil)
function Session:restart_server(callback)
	self.server:restart(callback)
end

---Connect client to server
---@param callback function|nil Called with (success: boolean, err: string|nil)
function Session:connect_client(callback)
	if not self.server:is_running() and self.config.auto_start_server then
		self:start_server(function(success, err)
			if success then
				-- Server will auto-connect client via on_ready callback
				if callback then
					-- Wait a bit for connection to establish
					vim.defer_fn(function()
						callback(
							self.client:is_connected(),
							not self.client:is_connected() and "Failed to connect" or nil
						)
					end, 200)
				end
			else
				if callback then
					callback(false, err)
				end
			end
		end)
		return
	end

	self.client:connect(callback)
end

---Disconnect client
function Session:disconnect_client()
	self.client:disconnect()
end

---Send code to server
---@param code string Code to evaluate
---@param opts table|nil Options {log_input: boolean, ensure_connected: boolean}
function Session:send(code, opts)
	opts = opts or {}
	opts.ensure_connected = opts.ensure_connected ~= false -- Default true

	if not self.client:is_connected() and opts.ensure_connected then
		self:connect_client(function(success)
			if success then
				self.client:send(code, opts)
			else
				notify("Lila: Failed to connect to server", vim.log.levels.ERROR)
			end
		end)
		return
	end

	self.client:send(code, opts)
end

---Toggle server terminal visibility
function Session:toggle_server_terminal()
	self.server:toggle_terminal()
end

---Show server terminal
function Session:show_server_terminal()
	self.server:show_terminal()
end

---Hide server terminal
function Session:hide_server_terminal()
	self.server:hide_terminal()
end

---Toggle output buffer visibility
function Session:toggle_output()
	self.client:toggle_output()
end

---Show output buffer
function Session:show_output()
	self.client:show_output()
end

---Hide output buffer
function Session:hide_output()
	self.client:hide_output()
end

---Clear output buffer
function Session:clear_output()
	self.client:clear_output()
end

---Get server status
---@return table {running: boolean, state: string}
function Session:get_server_status()
	return {
		running = self.server:is_running(),
		state = self.server:get_state(),
	}
end

---Get client status
---@return table {connected: boolean, state: string}
function Session:get_client_status()
	return {
		connected = self.client:is_connected(),
		state = self.client:get_state(),
	}
end

---Get full session status
---@return table {server: table, client: table, session_id: string}
function Session:get_status()
	return {
		server = self:get_server_status(),
		client = self:get_client_status(),
		session_id = self.client.session_id,
	}
end

---Cleanup all resources
function Session:cleanup()
	if self.client then
		self.client:cleanup()
	end
	if self.server then
		self.server:cleanup()
	end
end

return M
