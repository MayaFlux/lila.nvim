---Frame Lila replies and match them to requests in send order.
---@module 'lila.client'

local connection = require("lila.connection")
local address = require("lila.address")
local output_mod = require("lila.output")
local notify = vim.notify

local M = {}

---@class Client
---@field conn Connection|nil Connection instance
---@field session_id string Session identifier
---@field output LilaOutput Output buffer and window owner
---@field config table Client configuration
---@field message_queue table[] Queue for messages sent before connection
---@field pending table[] Requests awaiting one line each
---@field receive_buffer string Incomplete incoming reply line
---@field connect_waiters function[] Callbacks awaiting one connection attempt
---@field last_ping_ms number|nil Most recent ping round-trip time
---@field resolved_address LilaAddress|nil Most recently resolved endpoint
---@field on_response function|nil Callback for responses
local Client = {}
Client.__index = Client

---Create new client instance
---@param config table Configuration with address and optional response callback
---@return Client
function M.new(config)
	config = config or {}

	local self = setmetatable({
		conn = nil,
		session_id = config.session_id or tostring(vim.uv.now()),
		output = output_mod.new(),
		config = config,
		message_queue = {},
		pending = {},
		receive_buffer = "",
		connect_waiters = {},
		last_ping_ms = nil,
		on_response = config.on_response,
	}, Client)

	return self
end

---Append a protocol result to the output owner.
---@param text string
function Client:_append_output(text)
	self.output:append(text)
end

---Show the output buffer.
function Client:show_output()
	self.output:show()
end

---Hide the output window.
function Client:hide_output()
	self.output:hide()
end

---Toggle output visibility.
function Client:toggle_output()
	self.output:toggle()
end

---Clear the output buffer.
function Client:clear_output()
	self.output:clear()
end

---Handle incoming data from server
---@param data string Raw data
function Client:_handle_data(data)
	self.receive_buffer = self.receive_buffer .. data

	while true do
		local newline = self.receive_buffer:find("\n", 1, true)
		if not newline then
			break
		end

		local line = self.receive_buffer:sub(1, newline - 1):gsub("\r$", "")
		self.receive_buffer = self.receive_buffer:sub(newline + 1)

		local item = table.remove(self.pending, 1)
		local response

		if line == "" then
			response = { status = "success", message = "" }
		else
			local ok, decoded = pcall(vim.json.decode, line)
			if ok and type(decoded) == "table" and decoded.status then
				response = decoded
			else
				response = { status = "raw", data = line }
			end
		end

		if response.status == "error" then
			local message = response.message or "Unknown error"
			self:_append_output("<<< ✗ ERROR: " .. message)
			notify("Lila: " .. message, vim.log.levels.ERROR)
		elseif response.status == "raw" then
			self:_append_output("<<< " .. response.data)
		elseif item and item.kind ~= "session" and item.kind ~= "ping" then
			self:_append_output("<<< ✓ " .. (response.message or ""))
		end

		if item and item.kind == "ping" and response.status == "success" then
			self.last_ping_ms = (vim.uv.hrtime() - item.started) / 1000000
		end

		if item and item.callback then
			item.callback(response)
		end
		if self.on_response then
			self.on_response(response)
		end
	end
end

---Fail all in-flight and queued requests exactly once.
---@param err string
function Client:_fail_pending(err)
	self.receive_buffer = ""
	local response = { status = "error", message = err }
	local pending = self.pending
	local queued = self.message_queue

	self.pending = {}
	self.message_queue = {}

	for _, item in ipairs(pending) do
		if item.callback then
			item.callback(response)
		end
	end

	for _, item in ipairs(queued) do
		if item.opts and item.opts.callback then
			item.opts.callback(response)
		end
	end
end

---Return the number of replies still expected or queued for connection.
---@return number
function Client:get_pending_count()
	return #self.pending + #self.message_queue
end

---Send session setup message
function Client:_setup_session()
	if not self.conn or not self.conn:is_connected() then
		return
	end

	self:_send_immediate("@session " .. self.session_id, { kind = "session", log_input = false })
end

---Flush queued messages
function Client:_flush_queue()
	if #self.message_queue == 0 then
		return
	end

	local queue = self.message_queue
	self.message_queue = {}
	for _, item in ipairs(queue) do
		self:_send_immediate(item.code, item.opts)
	end
end

---Send code immediately (assumes connected)
---@param code string Code to send
---@param opts table Options {log_input: boolean}
function Client:_send_immediate(code, opts)
	opts = opts or {}

	if opts.log_input then
		self:_append_output(">>> " .. code)
	end

	table.insert(self.pending, {
		kind = opts.kind or "eval",
		callback = opts.callback,
		started = vim.uv.hrtime(),
	})

	self.conn:write(code .. "\n", function(success, err)
		if not success then
			self:_fail_pending("Failed to send code: " .. (err or "unknown error"))
		end
	end)
end

---Connect to server
---@param callback function|nil Called with (success: boolean, err: string|nil)
---@param timeout number|nil Connection timeout in ms
function Client:connect(callback, timeout)
	if self.conn and self.conn:is_connected() then
		if callback then
			callback(true)
		end
		return
	end

	if callback then
		table.insert(self.connect_waiters, callback)
	end
	if self.conn and self.conn:get_state() == connection.State.CONNECTING then
		return
	end

	if self.conn then
		self.conn:disconnect()
	end

	local resolved, resolve_error = address.resolve(self.config.address)
	if not resolved then
		self:_fail_pending(resolve_error)
		for _, cb in ipairs(self.connect_waiters) do
			cb(false, resolve_error)
		end
		self.connect_waiters = {}
		return
	end

	self.resolved_address = resolved

	local conn
	conn = connection.new({
		address = resolved,
		on_data = function(data)
			if self.conn == conn then
				self:_handle_data(data)
			end
		end,
		on_state_change = function(state)
			if self.conn ~= conn then
				return
			end

			if state == connection.State.DISCONNECTED or state == connection.State.ERROR then
				self:_fail_pending("Disconnected from Lila")
			end
		end,
		on_error = function(err)
			if self.conn == conn then
				notify("Lila: Connection error - " .. err, vim.log.levels.ERROR)
			end
		end,
	})

	self.conn = conn
	conn:connect(function(success, err)
		if self.conn ~= conn then
			return
		end

		if success then
			self:_setup_session()
			self:_flush_queue()
		else
			self:_fail_pending(err or "Connection failed")
		end

		for _, cb in ipairs(self.connect_waiters) do
			cb(success, err)
		end
		self.connect_waiters = {}
	end, timeout)
end

---Disconnect from server
function Client:disconnect()
	if self.conn then
		self.conn:disconnect()
		notify("Lila: Disconnected", vim.log.levels.INFO)
	end

	self:_fail_pending("Disconnected")
end

---Send code to server
---@param code string Code to evaluate
---@param opts table|nil Options {log_input: boolean, ensure_connected: boolean}
function Client:send(code, opts)
	opts = opts or {}
	opts.log_input = opts.log_input ~= false

	if not self.conn or not self.conn:is_connected() then
		if opts.ensure_connected then
			table.insert(self.message_queue, { code = code, opts = opts })
			self:connect()
		else
			notify("Lila: Not connected to server", vim.log.levels.ERROR)
		end
		return
	end

	self:_send_immediate(code, opts)
end

---Measure a control round trip over the current connection.
---@param callback function|nil Receives the ping response
function Client:ping(callback)
	if not self:is_connected() then
		if callback then
			callback({ status = "error", message = "Not connected" })
		end
		return
	end

	self:_send_immediate("@ping", { kind = "ping", log_input = false, callback = callback })
end

---Check if connected
---@return boolean
function Client:is_connected()
	return self.conn and self.conn:is_connected() or false
end

---Get connection state
---@return string
function Client:get_state()
	if not self.conn then
		return connection.State.DISCONNECTED
	end
	return self.conn:get_state()
end

---Cleanup resources
function Client:cleanup()
	if self.conn then
		self.conn:disconnect()
	end

	self:_fail_pending("Cleanup")
	self.output:cleanup()
end

return M
