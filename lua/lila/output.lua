---Own the Lila output buffer and its window.
---@module 'lila.output'

local M = {}

---@class LilaOutput
---@field buffer number|nil Scratch buffer for protocol responses
---@field window number|nil Window showing the scratch buffer
---@field closed boolean Whether cleanup has invalidated pending appends
local Output = {}
Output.__index = Output

---Create output state without opening a buffer or window.
---@return LilaOutput
function M.new()
	return setmetatable({
		buffer = nil,
		window = nil,
		closed = false,
	}, Output)
end

---Create or retrieve the output scratch buffer.
---@return number
function Output:_get_buffer()
	if self.buffer and vim.api.nvim_buf_is_valid(self.buffer) then
		return self.buffer
	end

	local buffer = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_name(buffer, "lila-output")
	vim.api.nvim_set_option_value("filetype", "lila-output", { buf = buffer })
	vim.api.nvim_set_option_value("buftype", "nofile", { buf = buffer })
	vim.api.nvim_set_option_value("swapfile", false, { buf = buffer })

	vim.keymap.set("n", "q", function()
		self:hide()
	end, { buffer = buffer, silent = true, desc = "Hide Lila output" })

	self.buffer = buffer
	return buffer
end

---Append text after returning to Neovim's main loop.
---@param value string
function Output:append(value)
	vim.schedule(function()
		if self.closed then
			return
		end

		local buffer = self:_get_buffer()
		local lines = vim.split(value, "\n", { plain = true })
		local existing = vim.api.nvim_buf_get_lines(buffer, 0, -1, false)

		if #existing == 1 and existing[1] == "" then
			vim.api.nvim_buf_set_lines(buffer, 0, -1, false, lines)
		else
			vim.api.nvim_buf_set_lines(buffer, -1, -1, false, lines)
		end

		if self.window and vim.api.nvim_win_is_valid(self.window) then
			local line_count = vim.api.nvim_buf_line_count(buffer)
			vim.api.nvim_win_set_cursor(self.window, { line_count, 0 })
		end
	end)
end

---Show the output buffer in a lower split.
function Output:show()
	if self.closed then
		return
	end

	local buffer = self:_get_buffer()
	if self.window and vim.api.nvim_win_is_valid(self.window) then
		vim.api.nvim_set_current_win(self.window)
		return
	end

	vim.cmd("botright split")
	self.window = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(self.window, buffer)
	vim.api.nvim_win_set_height(self.window, 15)
end

---Hide the output window while preserving its buffer.
function Output:hide()
	if self.window and vim.api.nvim_win_is_valid(self.window) then
		vim.api.nvim_win_close(self.window, false)
		self.window = nil
	end
end

---Toggle output visibility.
function Output:toggle()
	if self.window and vim.api.nvim_win_is_valid(self.window) then
		self:hide()
	else
		self:show()
	end
end

---Clear all text from the output buffer.
function Output:clear()
	if self.buffer and vim.api.nvim_buf_is_valid(self.buffer) then
		vim.api.nvim_buf_set_lines(self.buffer, 0, -1, false, {})
	end
end

---Prevent later appends and release buffer and window resources.
function Output:cleanup()
	self.closed = true
	self:hide()

	if self.buffer and vim.api.nvim_buf_is_valid(self.buffer) then
		vim.api.nvim_buf_delete(self.buffer, { force = true })
		self.buffer = nil
	end
end

return M
