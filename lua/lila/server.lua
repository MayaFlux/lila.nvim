local notify = vim.notify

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
---@field job_id number|nil Job ID of running server
---@field state string Current server state
---@field config table Server configuration
---@field term_buf number|nil Terminal buffer handle
---@field term_win number|nil Terminal window handle
---@field on_ready function|nil Callback when server is ready
---@field on_exit function|nil Callback when server exits
---@field on_state_change function|nil Callback for state changes
local Server = {}
Server.__index = Server

---Create new server instance
---@param config table Configuration {server_path, server_args, on_ready, on_exit, on_state_change}
---@return Server
function M.new(config)
	local self = setmetatable({
		job_id = nil,
		state = M.State.STOPPED,
		config = config or {},
		term_buf = nil,
		term_win = nil,
		on_ready = config.on_ready,
		on_exit = config.on_exit,
		on_state_change = config.on_state_change,
	}, Server)
	return self
end

---Set server state and trigger callback
---@param state string New state
function Server:_set_state(state)
	if self.state ~= state then
		self.state = state
		if self.on_state_change then
			vim.schedule(function()
				self.on_state_change(state)
			end)
		end
	end
end

---Create terminal buffer for server output
---@param show boolean Whether to show the buffer immediately
---@return number buffer Buffer handle
function Server:_create_terminal_buffer(show)
	if self.term_buf and vim.api.nvim_buf_is_valid(self.term_buf) then
		if show then
			self:show_terminal()
		end
		return self.term_buf
	end

	local buf = vim.api.nvim_create_buf(true, true)
	vim.api.nvim_buf_set_name(buf, "lila-server")
	vim.api.nvim_set_option_value("filetype", "lila-server", { buf = buf })
	vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
	vim.api.nvim_set_option_value("swapfile", false, { buf = buf })

	-- Buffer-local keymaps
	vim.api.nvim_buf_set_keymap(buf, "n", "q", ":lua require('lila.server').hide_terminal()<CR>", {
		noremap = true,
		silent = true,
		desc = "Hide server terminal",
	})

	self.term_buf = buf

	if show then
		self:show_terminal()
	end

	return buf
end

---Show terminal buffer in a window
function Server:show_terminal()
	if not self.term_buf or not vim.api.nvim_buf_is_valid(self.term_buf) then
		self:_create_terminal_buffer(false)
	end

	-- Check if already visible
	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		vim.api.nvim_set_current_win(self.term_win)
		return
	end

	-- Create new window
	self.term_win = vim.api.nvim_open_win(self.term_buf, true, {
		vertical = true,
	})
end

---Hide terminal window (keep buffer)
function Server:hide_terminal()
	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		vim.api.nvim_win_close(self.term_win, false)
		self.term_win = nil
	end
end

---Toggle terminal window visibility
function Server:toggle_terminal()
	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		self:hide_terminal()
	else
		self:show_terminal()
	end
end

---Start the server
---@param callback function|nil Called with (success: boolean, err: string|nil)
function Server:start(callback)
	if self.job_id then
		notify("Lila: Server is already running", vim.log.levels.WARN)
		if callback then
			callback(false, "Server already running")
		end
		return
	end

	self:_set_state(M.State.STARTING)

	local cur_win = vim.api.nvim_get_current_win()
	local buf = self:_create_terminal_buffer(true)
	local ready = false

	self.job_id = vim.fn.jobstart(self.config.server_path, {
		cwd = vim.fn.getcwd(),
		term = true,
		on_stdout = function(_, data, _)
			for _, line in ipairs(data) do
				if line:match("LILA_SERVER_READY") and not ready then
					ready = true
					vim.schedule(function()
						self:_set_state(M.State.RUNNING)
						notify("Lila: Server ready", vim.log.levels.INFO)
						if self.on_ready then
							self.on_ready()
						end
						if callback then
							callback(true)
						end
					end)
				end
			end
		end,
		on_exit = function(_, exit_code, _)
			local prev_job_id = self.job_id
			self.job_id = nil
			self:_set_state(M.State.STOPPED)

			vim.schedule(function()
				local msg = "Lila: Server stopped"
				if exit_code ~= 0 then
					msg = msg .. " (exit code: " .. exit_code .. ")"
				end
				notify(msg, exit_code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR)

				if self.on_exit then
					self.on_exit(exit_code)
				end

				-- If we never got ready signal, call callback with failure
				if not ready and callback then
					callback(false, "Server exited before ready signal")
				end
			end)
		end,
		stdout_buffered = false,
		stderr_buffered = false,
	})

	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		vim.api.nvim_set_current_win(cur_win)
	end

	if self.job_id <= 0 then
		self.job_id = nil
		self:_set_state(M.State.STOPPED)
		notify("Lila: Failed to start server", vim.log.levels.ERROR)
		if callback then
			callback(false, "Failed to start server process")
		end
	end
end

---Stop the server
---@param callback function|nil Called when stopped
function Server:stop(callback)
	if not self.job_id then
		notify("Lila: Server is not running", vim.log.levels.WARN)
		if callback then
			callback()
		end
		return
	end

	self:_set_state(M.State.STOPPING)
	vim.fn.jobstop(self.job_id)

	-- Give it a moment to clean up, then force if needed
	vim.defer_fn(function()
		if self.job_id then
			vim.fn.jobstop(self.job_id)
			self.job_id = nil
			self:_set_state(M.State.STOPPED)
		end
		if callback then
			callback()
		end
	end, 1000)
end

---Restart the server
---@param callback function|nil Called with (success: boolean, err: string|nil)
function Server:restart(callback)
	if not self.job_id then
		self:start(callback)
		return
	end

	self:stop(function()
		-- Small delay before restarting
		vim.defer_fn(function()
			self:start(callback)
		end, 500)
	end)
end

---Check if server is running
---@return boolean
function Server:is_running()
	return self.job_id ~= nil
end

---Get current state
---@return string
function Server:get_state()
	return self.state
end

---Cleanup resources
function Server:cleanup()
	if self.job_id then
		self:stop()
	end
	if self.term_win and vim.api.nvim_win_is_valid(self.term_win) then
		vim.api.nvim_win_close(self.term_win, true)
	end
	if self.term_buf and vim.api.nvim_buf_is_valid(self.term_buf) then
		vim.api.nvim_buf_delete(self.term_buf, { force = true })
	end
end

return M
