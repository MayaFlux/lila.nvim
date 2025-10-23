local connection = require("lila.connection")
local notify = vim.notify

local M = {}

---@class Client
---@field conn Connection|nil Connection instance
---@field session_id string Session identifier
---@field output_buf number|nil Output buffer handle
---@field output_win number|nil Output window handle
---@field config table Client configuration
---@field message_queue table[] Queue for messages sent before connection
---@field on_response function|nil Callback for responses
local Client = {}
Client.__index = Client

---Create new client instance
---@param config table Configuration {host, port, session_id, on_response}
---@return Client
function M.new(config)
	config = config or {}

	local self = setmetatable({
		conn = nil,
		session_id = config.session_id or tostring(vim.uv.now()),
		output_buf = nil,
		output_win = nil,
		config = config,
		message_queue = {},
		on_response = config.on_response,
	}, Client)

	return self
end

---Create or get output buffer
---@param show boolean Whether to show the buffer
---@return number buffer Buffer handle
function Client:_get_output_buffer(show)
	if self.output_buf and vim.api.nvim_buf_is_valid(self.output_buf) then
		if show then
			self:show_output()
		end
		return self.output_buf
	end

	local buf = vim.api.nvim_create_buf(true, true)
	vim.api.nvim_buf_set_name(buf, "lila-output")
	vim.api.nvim_set_option_value("filetype", "lila-output", { buf = buf })
	vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
	vim.api.nvim_set_option_value("swapfile", false, { buf = buf })
	vim.api.nvim_set_option_value("modifiable", true, { buf = buf })

	-- Buffer-local keymaps
	vim.api.nvim_buf_set_keymap(buf, "n", "q", ":lua require('lila.client').hide_output()<CR>", {
		noremap = true,
		silent = true,
		desc = "Hide output buffer",
	})

	self.output_buf = buf

	if show then
		self:show_output()
	end

	return buf
end

---Append text to output buffer
---@param text string Text to append
function Client:_append_output(text)
	vim.schedule(function()
		local buf = self:_get_output_buffer(false)

		if not vim.api.nvim_buf_is_valid(buf) then
			return
		end

		local lines = vim.split(text, "\n")
		vim.api.nvim_buf_set_lines(buf, -1, -1, false, lines)

		-- Auto-scroll if window is visible
		if self.output_win and vim.api.nvim_win_is_valid(self.output_win) then
			local line_count = vim.api.nvim_buf_line_count(buf)
			vim.api.nvim_win_set_cursor(self.output_win, { line_count, 0 })
		end
	end)
end

---Show output buffer in window
function Client:show_output()
	if not self.output_buf or not vim.api.nvim_buf_is_valid(self.output_buf) then
		self:_get_output_buffer(false)
	end

	-- Check if already visible
	if self.output_win and vim.api.nvim_win_is_valid(self.output_win) then
		vim.api.nvim_set_current_win(self.output_win)
		return
	end

	-- Create new split window
	vim.cmd("botright split")
	self.output_win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(self.output_win, self.output_buf)
	vim.api.nvim_win_set_height(self.output_win, 15)
end

---Hide output window
function Client:hide_output()
	if self.output_win and vim.api.nvim_win_is_valid(self.output_win) then
		vim.api.nvim_win_close(self.output_win, false)
		self.output_win = nil
	end
end

---Toggle output window visibility
function Client:toggle_output()
	if self.output_win and vim.api.nvim_win_is_valid(self.output_win) then
		self:hide_output()
	else
		self:show_output()
	end
end

---Clear output buffer
function Client:clear_output()
	if self.output_buf and vim.api.nvim_buf_is_valid(self.output_buf) then
		vim.api.nvim_buf_set_lines(self.output_buf, 0, -1, false, {})
	end
end

---Handle incoming data from server
---@param data string Raw data
function Client:_handle_data(data)
	if not data or data == "" then
		return
	end

	-- Try to parse as JSON
	local ok, response = pcall(vim.json.decode, data)
	if not ok then
		-- Raw text response
		self:_append_output("<<< " .. data)
		if self.on_response then
			self.on_response({ status = "raw", data = data })
		end
		return
	end

	-- Structured response
	if response.status == "success" then
		local msg = response.message or "Success"
		self:_append_output("<<< ✓ " .. msg)
		if self.on_response then
			self.on_response(response)
		end
	elseif response.status == "error" then
		local error_msg = response.message or "Unknown error"
		self:_append_output("<<< ✗ ERROR: " .. error_msg)
		notify("Lila: " .. error_msg, vim.log.levels.ERROR)
		if self.on_response then
			self.on_response(response)
		end
	else
		-- Generic response
		if response.result then
			self:_append_output("<<< " .. vim.inspect(response.result))
		end
		if self.on_response then
			self.on_response(response)
		end
	end
end

---Send session setup message
function Client:_setup_session()
	if not self.conn or not self.conn:is_connected() then
		return
	end

	local msg = string.format("@session %s\n", self.session_id)
	self.conn:write(msg)
end

---Flush queued messages
function Client:_flush_queue()
	if #self.message_queue == 0 then
		return
	end

	for _, item in ipairs(self.message_queue) do
		self:_send_immediate(item.code, item.opts)
	end

	self.message_queue = {}
end

---Send code immediately (assumes connected)
---@param code string Code to send
---@param opts table Options {log_input: boolean}
function Client:_send_immediate(code, opts)
	opts = opts or {}

	if opts.log_input then
		self:_append_output(">>> " .. code)
	end

	self.conn:write(code .. "\n", function(success, err)
		if not success then
			notify("Lila: Failed to send code - " .. (err or "unknown error"), vim.log.levels.ERROR)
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

	-- Clean up old connection if exists
	if self.conn then
		self.conn:disconnect()
	end

	-- Create new connection
	self.conn = connection.new({
		host = self.config.host or "127.0.0.1",
		port = self.config.port or 9090,
		on_data = function(data)
			self:_handle_data(data)
		end,
		on_state_change = function(state)
			if state == connection.State.CONNECTED then
				self:_setup_session()
				self:_flush_queue()
			elseif state == connection.State.DISCONNECTED then
				notify("Lila: Disconnected from server", vim.log.levels.WARN)
			end
		end,
		on_error = function(err)
			notify("Lila: Connection error - " .. err, vim.log.levels.ERROR)
		end,
	})

	self.conn:connect(callback, timeout)
end

---Disconnect from server
function Client:disconnect()
	if self.conn then
		self.conn:disconnect()
		notify("Lila: Disconnected", vim.log.levels.INFO)
	end
end

---Send code to server
---@param code string Code to evaluate
---@param opts table|nil Options {log_input: boolean, ensure_connected: boolean}
function Client:send(code, opts)
	opts = opts or {}
	opts.log_input = opts.log_input ~= false -- Default true

	if not self.conn or not self.conn:is_connected() then
		if opts.ensure_connected then
			-- Queue and try to connect
			table.insert(self.message_queue, { code = code, opts = opts })
			self:connect()
		else
			notify("Lila: Not connected to server", vim.log.levels.ERROR)
		end
		return
	end

	self:_send_immediate(code, opts)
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
	if self.output_win and vim.api.nvim_win_is_valid(self.output_win) then
		vim.api.nvim_win_close(self.output_win, true)
	end
	if self.output_buf and vim.api.nvim_buf_is_valid(self.output_buf) then
		vim.api.nvim_buf_delete(self.output_buf, { force = true })
	end
end

return M
