local uv = vim.uv

local M = {}

---@class ConnectionState
---@field DISCONNECTED string
---@field CONNECTING string
---@field CONNECTED string
---@field ERROR string
M.State = {
	DISCONNECTED = "disconnected",
	CONNECTING = "connecting",
	CONNECTED = "connected",
	ERROR = "error",
}

---@class Connection
---@field handle userdata|nil TCP handle
---@field state string Current connection state
---@field host string
---@field port number
---@field on_data function|nil Callback for received data
---@field on_state_change function|nil Callback for state changes
---@field on_error function|nil Callback for errors
local Connection = {}
Connection.__index = Connection

---Create a new connection instance
---@param opts table Options {host, port, on_data, on_state_change, on_error}
---@return Connection
function M.new(opts)
	opts = opts or {}
	local self = setmetatable({
		handle = nil,
		state = M.State.DISCONNECTED,
		host = opts.host or "127.0.0.1",
		port = opts.port or 9090,
		on_data = opts.on_data,
		on_state_change = opts.on_state_change,
		on_error = opts.on_error,
	}, Connection)
	return self
end

---Set connection state and trigger callback
---@param state string New state
function Connection:_set_state(state)
	if self.state ~= state then
		self.state = state
		if self.on_state_change then
			vim.schedule(function()
				self.on_state_change(state)
			end)
		end
	end
end

---Handle error and trigger callback
---@param err string Error message
function Connection:_handle_error(err)
	self:_set_state(M.State.ERROR)
	if self.on_error then
		vim.schedule(function()
			self.on_error(err)
		end)
	end
end

---Start reading from connection
function Connection:_start_reading()
	if not self.handle then
		return
	end

	self.handle:read_start(function(err, data)
		if err then
			self:_handle_error("Read error: " .. err)
			self:disconnect()
			return
		end

		if data and self.on_data then
			vim.schedule(function()
				self.on_data(data)
			end)
		else
			self:disconnect()
		end
	end)
end

---Connect to server
---@param callback function|nil Called with (success: boolean, err: string|nil)
---@param timeout number|nil Timeout in milliseconds (optional, only if needed)
function Connection:connect(callback, timeout)
	if self.state == M.State.CONNECTED then
		if callback then
			vim.schedule(function()
				callback(true)
			end)
		end
		return
	end

	if self.state == M.State.CONNECTING then
		if callback then
			vim.schedule(function()
				callback(false, "Already connecting")
			end)
		end
		return
	end

	self:_set_state(M.State.CONNECTING)

	local handle = uv.new_tcp()
	local timer = nil
	local completed = false

	if timeout and timeout > 0 then
		timer = uv.new_timer()
		timer:start(timeout, 0, function()
			if not completed then
				completed = true
				if timer and not timer:is_closing() then
					timer:close()
				end
				if handle and not handle:is_closing() then
					handle:close()
				end
				self:_handle_error("Connection timeout after " .. timeout .. "ms")
				if callback then
					vim.schedule(function()
						callback(false, "Connection timeout after " .. timeout .. "ms")
					end)
				end
			end
		end)
	end

	handle:connect(self.host, self.port, function(err)
		if completed then
			return
		end
		completed = true

		if timer and not timer:is_closing() then
			timer:close()
		end

		if err then
			if handle and not handle:is_closing() then
				handle:close()
			end
			self:_handle_error("Connection failed: " .. err)
			if callback then
				vim.schedule(function()
					callback(false, err)
				end)
			end
			return
		end

		self.handle = handle
		self:_set_state(M.State.CONNECTED)
		self:_start_reading()

		if callback then
			vim.schedule(function()
				callback(true)
			end)
		end
	end)
end

---Write data to connection
---@param data string Data to send
---@param callback function|nil Called with (success: boolean, err: string|nil)
function Connection:write(data, callback)
	if not self.handle or self.state ~= M.State.CONNECTED then
		if callback then
			vim.schedule(function()
				callback(false, "Not connected")
			end)
		end
		return
	end

	self.handle:write(data, function(err)
		if err then
			self:_handle_error("Write error: " .. err)
			if callback then
				vim.schedule(function()
					callback(false, err)
				end)
			end
			return
		end

		if callback then
			vim.schedule(function()
				callback(true)
			end)
		end
	end)
end

---Disconnect from server
function Connection:disconnect()
	if self.handle then
		if not self.handle:is_closing() then
			self.handle:read_stop()
			self.handle:close()
		end
		self.handle = nil
	end
	self:_set_state(M.State.DISCONNECTED)
end

---Check if connected
---@return boolean
function Connection:is_connected()
	return self.state == M.State.CONNECTED
end

---Get current state
---@return string
function Connection:get_state()
	return self.state
end

return M
