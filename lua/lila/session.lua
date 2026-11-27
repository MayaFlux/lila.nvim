---Coordinate the Lila client and optional standalone server process.
---@module 'lila.session'

local address = require("lila.address")
local server_mod = require("lila.server")
local client_mod = require("lila.client")

local M = {}

---@class Session
---@field server Server Managed standalone server process
---@field client Client Lila protocol client
---@field config table Plugin configuration
---@field server_config table Optional standalone server configuration
---@field auto_connect boolean Connect when a managed server becomes ready
---@field pending_connect_callbacks function[] Callbacks awaiting server readiness
---@field managed_address string|nil Address served by the managed standalone process
local Session = {}
Session.__index = Session

---Create a session with a local endpoint unless TCP was chosen explicitly.
---@param config table Plugin configuration
---@return Session
function M.new(config)
	config = config or {}
	local server_config = config.server or {}

	local self = setmetatable({
		config = config,
		server_config = server_config,
		auto_connect = config.auto_connect ~= false,
		pending_connect_callbacks = {},
		managed_address = nil,
	}, Session)

	self.client = client_mod.new({ address = config.address or "auto" })
	self.server = server_mod.new({
		server_path = server_config.path or "lila_server",
		server_args = server_config.args or {},
		on_ready = function()
			self:_server_ready()
		end,
		on_exit = function(exit_code)
			self:_server_exited(exit_code)
		end,
	})

	return self
end

---Check whether a process may be started and align its port with the address.
---@param callback function|nil
---@return boolean
function Session:_server_allowed(callback)
	if not self.server_config.enabled then
		if callback then
			callback(false, "Standalone server is disabled")
		end
		return false
	end

	if type(self.client.config.address) ~= "string" or not self.client.config.address:match("^tcp:") then
		if callback then
			callback(false, "Standalone server requires an explicit TCP address")
		end
		return false
	end

	local resolved, err = address.resolve(self.client.config.address)
	if not resolved or resolved.kind ~= "tcp" then
		if callback then
			callback(false, err or "Standalone server requires an explicit TCP address")
		end
		return false
	end
	if resolved.host ~= "127.0.0.1" then
		if callback then
			callback(false, "Standalone server listens on 127.0.0.1 only")
		end
		return false
	end

	local args = vim.deepcopy(self.server_config.args or {})
	local configured_port
	local found_port = false

	for index, arg in ipairs(args) do
		if arg == "-p" or arg == "--port" then
			found_port = true
			configured_port = tonumber(args[index + 1])
			break
		end
	end

	if found_port and not configured_port then
		if callback then
			callback(false, "Standalone server has an invalid -p port")
		end
		return false
	end

	if configured_port and configured_port ~= resolved.port then
		if callback then
			callback(false, "Standalone server port differs from the selected TCP address")
		end
		return false
	end

	if not configured_port then
		table.insert(args, "-p")
		table.insert(args, tostring(resolved.port))
	end

	self.server.config.server_args = args
	self.managed_address = self.client.config.address
	return true
end

---Start the optional standalone server.
---@param callback function|nil Receives success and optional error
function Session:start_server(callback)
	if self:_server_allowed(callback) then
		self.server:start(callback)
	end
end

---Stop the optional standalone server and its client connection.
---@param callback function|nil
function Session:stop_server(callback)
	if not self.server:is_running() and not self:_server_allowed(callback) then
		return
	end

	if self.client.config.address == self.managed_address then
		self.client:disconnect()
	end
	self.server:stop(callback)
end

---Restart the optional standalone server.
---@param callback function|nil Receives success and optional error
function Session:restart_server(callback)
	if self:_server_allowed(callback) then
		self.server:restart(callback)
	end
end

---Finish callbacks waiting for the managed process to connect.
---@param ok boolean
---@param err string|nil
function Session:_finish_connect_waiters(ok, err)
	local callbacks = self.pending_connect_callbacks
	self.pending_connect_callbacks = {}

	for _, callback in ipairs(callbacks) do
		callback(ok, err)
	end
end

---Connect after the managed process announces readiness.
function Session:_server_ready()
	if self.client.config.address ~= self.managed_address then
		self:_finish_connect_waiters(false, "Selected Lila address changed")
		return
	end

	if not self.auto_connect and #self.pending_connect_callbacks == 0 then
		return
	end

	self.client:connect(function(ok, err)
		self:_finish_connect_waiters(ok, err)
	end)
end

---Fail connection requests if the managed process exits.
---@param exit_code number
function Session:_server_exited(exit_code)
	if self.client.config.address == self.managed_address and self.client:is_connected() then
		self.client:disconnect()
	end

	self:_finish_connect_waiters(false, "Server exited with code " .. tostring(exit_code))
end

---Connect to the configured endpoint, starting the optional process if needed.
---@param callback function|nil Receives success and optional error
function Session:connect_client(callback)
	if self.client:is_connected() then
		if callback then
			callback(true)
		end
		return
	end

	local selected = self.client.config.address
	local selected_tcp = type(selected) == "string" and selected:match("^tcp:")

	if self.server_config.enabled and selected_tcp and self.server:get_state() ~= server_mod.State.RUNNING then
		if not self:_server_allowed(callback) then
			return
		end

		if callback then
			table.insert(self.pending_connect_callbacks, callback)
		end

		if self.server:get_state() == server_mod.State.STARTING then
			return
		end

		self.server:start(function(ok, err)
			if ok then
				return
			end

			self:_finish_connect_waiters(false, err)
		end)
		return
	end

	self.client:connect(callback)
end

---Connect to a user-selected address, retaining the old host/port call form.
---@param target string
---@param port number|function|nil
---@param callback function|nil
function Session:connect_host(target, port, callback)
	if type(port) == "function" then
		callback = port
		port = nil
	end

	if port then
		target = "tcp:" .. target .. ":" .. tostring(port)
	end

	local resolved, err = address.resolve(target)
	if not resolved then
		if callback then
			callback(false, err)
		end
		return
	end

	self:_finish_connect_waiters(false, "Selected Lila address changed")
	self.client:disconnect()
	self.client.config.address = target
	self.client:connect(callback)
end

---Disconnect the client while leaving the managed process alone.
function Session:disconnect_client()
	self.client:disconnect()
end

---Send code, connecting to the selected endpoint when necessary.
---@param code string
---@param opts table|nil
function Session:send(code, opts)
	opts = opts or {}

	if not self.client:is_connected() and opts.ensure_connected ~= false then
		table.insert(self.client.message_queue, { code = code, opts = opts })
		self:connect_client(function(ok, err)
			if not ok then
				local message = err or "Connection failed"
				self.client:_fail_pending(message)
				vim.notify("Lila: Failed to connect - " .. message, vim.log.levels.ERROR)
			end
		end)
		return
	end

	self.client:send(code, opts)
end

---Toggle the managed server's output window.
function Session:toggle_server_terminal()
	self.server:toggle_terminal()
end

---Show the managed server's output window.
function Session:show_server_terminal()
	self.server:show_terminal()
end

---Hide the managed server's output window.
function Session:hide_server_terminal()
	self.server:hide_terminal()
end

---Toggle the evaluation output window.
function Session:toggle_output()
	self.client:toggle_output()
end

---Show the evaluation output window.
function Session:show_output()
	self.client:show_output()
end

---Hide the evaluation output window.
function Session:hide_output()
	self.client:hide_output()
end

---Clear the evaluation output buffer.
function Session:clear_output()
	self.client:clear_output()
end

---Report the selected address and current process/client state.
---@return table
function Session:get_status()
	local resolved = address.resolve(self.client.config.address)

	return {
		address = self.client.config.address,
		resolved_address = resolved and resolved.display or nil,
		session_id = self.client.session_id,
		server = {
			enabled = self.server_config.enabled == true,
			running = self.server:is_running(),
			state = self.server:get_state(),
		},
		client = {
			connected = self.client:is_connected(),
			state = self.client:get_state(),
			pending = self.client:get_pending_count(),
			ping_ms = self.client.last_ping_ms,
		},
	}
end

---Release the client and managed process resources.
function Session:cleanup()
	self.client:cleanup()
	self.server:cleanup()
end

return M
