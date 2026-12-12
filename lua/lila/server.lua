---Manage the optional standalone TCP lila_server process.
---@module 'lila.server'

local M = {}

---@class ServerState
---@field STOPPED string
---@field STARTING string
---@field RUNNING string
---@field STOPPING string
M.State = {
	STOPPED = "stopped",
	STARTING = "starting",
	RUNNING = "running",
	STOPPING = "stopping",
}

---@class Server
---@field config table Executable path and argv
---@field job_id number|nil Neovim job identifier
---@field state string Current process state
---@field term_buf number|nil Process output buffer
---@field term_win number|nil Process output window
---@field stdout_partial string Incomplete stdout line
---@field stop_callbacks function[] Callbacks awaiting process exit
---@field on_ready function|nil Readiness callback
---@field on_exit function|nil Process exit callback
---@field on_state_change function|nil Process state callback
---@field closed boolean Cleanup has released this manager
local Server = {}
Server.__index = Server

---Create a process manager without starting the process.
---@param config table Path, argv, and lifecycle callbacks
---@return Server
function M.new(config)
	config = config or {}

	return setmetatable({
		config = config,
		job_id = nil,
		state = M.State.STOPPED,
		term_buf = nil,
		term_win = nil,
		stdout_partial = "",
		stop_callbacks = {},
		on_ready = config.on_ready,
		on_exit = config.on_exit,
		on_state_change = config.on_state_change,
		closed = false,
	}, Server)
end

---Update the process state and notify its owner.
---@param state string
function Server:_set_state(state)
	if self.state == state then
		return
	end

	self.state = state
	if self.on_state_change then
		self.on_state_change(state)
	end
end

---Create the output buffer and its local close mapping.
---@return number
function Server:_create_terminal_buffer()
	if self.term_buf and vim.api.nvim_buf_is_valid(self.term_buf) then
		return self.term_buf
	end

	local buffer = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_name(buffer, "lila-server")
	vim.api.nvim_set_option_value("buftype", "nofile", { buf = buffer })
	vim.api.nvim_set_option_value("filetype", "lila-server", { buf = buffer })
	vim.api.nvim_set_option_value("swapfile", false, { buf = buffer })

	vim.keymap.set("n", "q", function()
		self:hide_terminal()
	end, { buffer = buffer, silent = true, desc = "Hide Lila server output" })

	self.term_buf = buffer
	return buffer
end

---Append complete process output lines to the scratch buffer.
---@param lines string[]
function Server:_append_lines(lines)
	if self.closed or #lines == 0 then
		return
	end

	local buffer = self:_create_terminal_buffer()
	local existing = vim.api.nvim_buf_get_lines(buffer, 0, -1, false)
	if #existing == 1 and existing[1] == "" then
		vim.api.nvim_buf_set_lines(buffer, 0, -1, false, lines)
	else
		vim.api.nvim_buf_set_lines(buffer, -1, -1, false, lines)
	end
end

---Assemble stdout fragments and detect one complete readiness line.
---@param data string[]
---@param callback function|nil
function Server:_consume_stdout(data, callback)
	local complete = {}

	for index, fragment in ipairs(data) do
		self.stdout_partial = self.stdout_partial .. fragment

		if index < #data then
			local line = self.stdout_partial:gsub("\r$", "")
			self.stdout_partial = ""
			table.insert(complete, line)

			if self.state == M.State.STARTING and line:find("LILA_SERVER_READY", 1, true) then
				self:_set_state(M.State.RUNNING)
				if self.on_ready then
					self.on_ready()
				end
				if callback then
					callback(true)
				end
			end
		end
	end

	self:_append_lines(complete)
end

---Open the process output in a split.
function Server:show_terminal()
	local buffer = self:_create_terminal_buffer()

	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		vim.api.nvim_set_current_win(self.term_win)
		return
	end

	vim.cmd("botright vsplit")
	self.term_win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(self.term_win, buffer)
end

---Close the process output split while keeping the buffer.
function Server:hide_terminal()
	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		vim.api.nvim_win_close(self.term_win, false)
		self.term_win = nil
	end
end

---Toggle the process output split.
function Server:toggle_terminal()
	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		self:hide_terminal()
	else
		self:show_terminal()
	end
end

---Start the configured executable and wait for LILA_SERVER_READY.
---@param callback function|nil Receives success and optional error
function Server:start(callback)
	if self.closed then
		if callback then
			callback(false, "Server manager is closed")
		end
		return
	end

	if self.job_id then
		if callback then
			callback(false, "Server already running")
		end
		return
	end

	local argv = { self.config.server_path or "lila_server" }
	vim.list_extend(argv, self.config.server_args or {})

	self.stdout_partial = ""
	self:_set_state(M.State.STARTING)

	local started, job_id = pcall(vim.fn.jobstart, argv, {
		cwd = vim.fn.getcwd(),
		stdout_buffered = false,
		stderr_buffered = false,
		on_stdout = function(_, data)
			self:_consume_stdout(data, callback)
		end,
		on_stderr = function(_, data)
			local lines = {}
			for _, line in ipairs(data) do
				if line ~= "" then
					table.insert(lines, line)
				end
			end
			self:_append_lines(lines)
		end,
		on_exit = function(_, exit_code)
			local was_starting = self.state == M.State.STARTING
			self.job_id = nil
			self:_set_state(M.State.STOPPED)

			if was_starting and callback then
				callback(false, "Server exited before ready signal")
			end
			if self.on_exit then
				self.on_exit(exit_code)
			end

			local callbacks = self.stop_callbacks
			self.stop_callbacks = {}
			for _, stopped in ipairs(callbacks) do
				stopped()
			end
		end,
	})

	if not started or job_id <= 0 then
		self:_set_state(M.State.STOPPED)
		if callback then
			callback(false, "Failed to start server process: " .. tostring(job_id))
		end
		return
	end

	self.job_id = job_id
end

---Stop the managed process and call back after it exits.
---@param callback function|nil
function Server:stop(callback)
	if not self.job_id then
		if callback then
			callback()
		end
		return
	end

	if callback then
		table.insert(self.stop_callbacks, callback)
	end

	if self.state ~= M.State.STOPPING then
		self:_set_state(M.State.STOPPING)
		vim.fn.jobstop(self.job_id)
	end
end

---Restart the managed process after its previous instance exits.
---@param callback function|nil Receives success and optional error
function Server:restart(callback)
	self:stop(function()
		self:start(callback)
	end)
end

---Return whether the process exists.
---@return boolean
function Server:is_running()
	return self.job_id ~= nil
end

---Return the process state.
---@return string
function Server:get_state()
	return self.state
end

---Stop the process and release its output window and buffer.
function Server:cleanup()
	self.closed = true
	self:stop()
	self:hide_terminal()

	if self.term_buf and vim.api.nvim_buf_is_valid(self.term_buf) then
		vim.api.nvim_buf_delete(self.term_buf, { force = true })
		self.term_buf = nil
	end
end

return M
