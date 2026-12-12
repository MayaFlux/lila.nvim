---Own one libuv connection to a resolved Lila endpoint.
---@module 'lila.connection'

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
---@field address table Resolved Unix socket, Windows named pipe, or explicit TCP address
---@field handle userdata|nil Active libuv stream handle
---@field timer userdata|nil Active connection timeout timer
---@field state string Current connection state
---@field generation number Invalidates callbacks from earlier streams
---@field connect_callback function|nil Callback waiting for a connection attempt
---@field on_data function|nil Data callback delivered on Neovim's main loop
---@field on_state_change function|nil State callback delivered on Neovim's main loop
---@field on_error function|nil Error callback delivered on Neovim's main loop
---@field os string Operating system used to select a native stream
local Connection = {}
Connection.__index = Connection

---Deliver a callback on Neovim's main loop.
---@param callback function|nil
---@param ... any
local function later(callback, ...)
	if not callback then
		return
	end

	local args = { ... }
	vim.schedule(function()
		callback(unpack(args))
	end)
end

---Create a connection without opening its handle.
---@param opts table Resolved address and data, state, error callbacks
---@return Connection
function M.new(opts)
	assert(opts and opts.address, "Lila connection needs a resolved address")

	return setmetatable({
		address = opts.address,
		handle = nil,
		timer = nil,
		state = M.State.DISCONNECTED,
		generation = 0,
		connect_callback = nil,
		on_data = opts.on_data,
		on_error = opts.on_error,
		on_state_change = opts.on_state_change,
		os = opts.os or uv.os_uname().sysname,
	}, Connection)
end

---Update state and notify observers.
---@param state string
function Connection:_set_state(state)
	if self.state == state then
		return
	end

	self.state = state
	later(self.on_state_change, state)
end

---Close the timer and stream belonging to this connection.
function Connection:_close_handles()
	if self.timer then
		if not self.timer:is_closing() then
			self.timer:close()
		end
		self.timer = nil
	end

	if self.handle then
		if not self.handle:is_closing() then
			if self.state == M.State.CONNECTED then
				self.handle:read_stop()
			end
			self.handle:close()
		end
		self.handle = nil
	end
end

---Complete the one callback awaiting a connection attempt.
---@param ok boolean
---@param err string|nil
function Connection:_finish_connect(ok, err)
	local callback = self.connect_callback
	self.connect_callback = nil
	later(callback, ok, err)
end

---Fail the current attempt or connected stream.
---@param err string
function Connection:_fail(err)
	self.generation = self.generation + 1

	local was_connecting = self.state == M.State.CONNECTING
	self:_close_handles()
	self:_set_state(M.State.ERROR)

	later(self.on_error, err)
	if was_connecting then
		self:_finish_connect(false, err)
	end
end

---Connect over TCP, a local socket, or a Windows named pipe.
---Deliver data and terminal read events in stream order on the main loop.
---@param callback function|nil Receives success and optional error
---@param timeout number|nil Milliseconds
function Connection:connect(callback, timeout)
	if self.state == M.State.CONNECTED then
		later(callback, true)
		return
	end

	if self.state == M.State.CONNECTING then
		later(callback, false, "Already connecting")
		return
	end

	self.generation = self.generation + 1
	local generation = self.generation
	self.connect_callback = callback
	self:_set_state(M.State.CONNECTING)

	local address = self.address
	if address.kind == "tcp" then
		self.handle = uv.new_tcp()
	elseif address.kind == "unix" and self.os == "Windows_NT" then
		local stream, err = require("lila.windows_unix").new()
		if not stream then
			self:_fail(err or "Could not create a Windows AF_UNIX socket")
			return
		end
		self.handle = stream
	elseif address.kind == "unix" or address.kind == "pipe" then
		self.handle = uv.new_pipe(false)
	else
		self:_fail("Unsupported Lila address kind")
		return
	end

	if not self.handle then
		self:_fail("Could not create a libuv handle")
		return
	end

	if timeout and timeout > 0 then
		self.timer = uv.new_timer()
		self.timer:start(timeout, 0, function()
			if generation == self.generation then
				self:_fail("Connection timeout after " .. timeout .. "ms")
			end
		end)
	end

	local function connected(err)
		if generation ~= self.generation then
			return
		end

		if self.timer then
			self.timer:close()
			self.timer = nil
		end

		if err then
			self:_fail("Connection failed: " .. err)
			return
		end

		self:_set_state(M.State.CONNECTED)
		local read_ok, read_err = self.handle:read_start(function(read_error, data)
			if generation ~= self.generation then
				return
			end

			later(function()
				if generation ~= self.generation then
					return
				end

				if read_error then
					self:_fail("Read error: " .. read_error)
				elseif not data then
					self:disconnect()
				elseif self.on_data then
					self.on_data(data)
				end
			end)
		end)

		if not read_ok then
			self:_fail("Read start failed: " .. tostring(read_err))
			return
		end

		self:_finish_connect(true)
	end

	local ok, err
	if address.kind == "tcp" then
		ok, err = self.handle:connect(address.host, address.port, connected)
	else
		ok, err = self.handle:connect(address.path, connected)
	end

	if ok == nil or ok == false then
		self:_fail("Connection failed: " .. tostring(err))
	end
end

---Write exact bytes to the connected stream.
---@param data string
---@param callback function|nil Receives success and optional error
function Connection:write(data, callback)
	if self.state ~= M.State.CONNECTED or not self.handle then
		later(callback, false, "Not connected")
		return
	end

	local generation = self.generation
	local ok, err = self.handle:write(data, function(write_err)
		if generation ~= self.generation then
			return
		end

		if write_err then
			self:_fail("Write error: " .. write_err)
			later(callback, false, write_err)
		else
			later(callback, true)
		end
	end)

	if ok == nil or ok == false then
		self:_fail("Write error: " .. tostring(err))
		later(callback, false, err)
	end
end

---Close the stream and invalidate callbacks from an earlier generation.
function Connection:disconnect()
	self.generation = self.generation + 1
	self:_close_handles()
	self:_finish_connect(false, "Disconnected")
	self:_set_state(M.State.DISCONNECTED)
end

---Return whether the stream is connected.
---@return boolean
function Connection:is_connected()
	return self.state == M.State.CONNECTED
end

---Return the connection state.
---@return string
function Connection:get_state()
	return self.state
end

return M
