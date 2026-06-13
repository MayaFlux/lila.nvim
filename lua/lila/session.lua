local server_mod = require("lila.server")
local client_mod = require("lila.client")
local notify = vim.notify

local M = {}

---@class Session
---@field server Server Server instance
---@field client Client Client instance
---@field config table Session configuration
---@field auto_connect boolean Whether to auto-connect client when server is ready
---@field pending_connect_callbacks function[] Queue of callbacks waiting for connection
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
		auto_connect = config.auto_connect ~= false,
		pending_connect_callbacks = {},
	}, Session)

	self.server = server_mod.new({
		server_path = config.server_path or "lila_server",
		server_args = config.server_args or {},
		on_ready = function()
			if self.auto_connect then
				self.client:connect(function(success, err)
					for _, cb in ipairs(self.pending_connect_callbacks) do
						cb(success, err)
					end
					self.pending_connect_callbacks = {}
				end)
			else
				for _, cb in ipairs(self.pending_connect_callbacks) do
					cb(false, "auto_connect is disabled")
				end
				self.pending_connect_callbacks = {}
			end
		end,
		on_exit = function(exit_code)
			if exit_code ~= 0 and self.client then
				self.client:disconnect()
			end
			for _, cb in ipairs(self.pending_connect_callbacks) do
				cb(false, "Server exited with code " .. exit_code)
			end
			self.pending_connect_callbacks = {}
		end,
	})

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
	if self.client:is_connected() then
		if callback then
			callback(true)
		end
		return
	end

	if not self.server:is_running() and self.config.auto_start_server then
		if callback then
			table.insert(self.pending_connect_callbacks, callback)
		end

		self:start_server(function(success, err)
			if not success then
				for _, cb in ipairs(self.pending_connect_callbacks) do
					cb(false, err)
				end
				self.pending_connect_callbacks = {}
			end
		end)
		return
	end

	self.client:connect(callback)
end

---Connect directly to an already-running Lila instance (e.g. MayaFluxHost).
---No server is started or managed. The client's host/port are overridden for
---this call; subsequent reconnects will use the same address.
---@param host string Host to connect to
---@param port number Port to connect to
---@param callback function|nil Called with (success: boolean, err: string|nil)
function Session:connect_host(host, port, callback)
	if self.client:is_connected() then
		self.client:disconnect()
	end

	self.client.config.host = host
	self.client.config.port = port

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
	opts.ensure_connected = opts.ensure_connected ~= false

	if not self.client:is_connected() and opts.ensure_connected then
		self.client.message_queue = self.client.message_queue or {}
		table.insert(self.client.message_queue, { code = code, opts = opts })

		self:connect_client(function(success, err)
			if not success then
				notify("Lila: Failed to connect - " .. (err or "unknown error"), vim.log.levels.ERROR)
				return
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
