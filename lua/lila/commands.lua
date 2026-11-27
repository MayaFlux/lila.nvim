---Register Lila evaluation, connection, and output commands.
---@module 'lila.commands'

local extraction = require("lila.code_extraction")

---Flash highlight on a range of lines
---@param buf number Buffer handle
---@param start_line number 0-indexed start line
---@param end_line number 0-indexed end line (inclusive)
local function flash_range(buf, start_line, end_line)
	local ns = vim.api.nvim_create_namespace("lila_eval_flash")
	vim.hl.range(buf, ns, "IncSearch", { start_line, 0 }, { end_line, -1 })
	vim.defer_fn(function()
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	end, 500)
end

local M = {}

local session = nil

---Report a failed standalone process command to the user.
---@param ok boolean|nil
---@param err string|nil
local function report_server_result(ok, err)
	if ok == false then
		vim.notify("Lila: " .. (err or "Standalone server command failed"), vim.log.levels.ERROR)
	end
end

---Initialize with session instance
---@param session_instance Session The global session instance
function M.init(session_instance)
	session = session_instance
end

---Evaluate current line
function M.eval_line()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end

	local buf = vim.api.nvim_get_current_buf()
	local line_nr = vim.api.nvim_win_get_cursor(0)[1] - 1
	flash_range(buf, line_nr, line_nr)

	local code = extraction.get_current_line()
	if code and code ~= "" then
		session:send(code, { log_input = true })
	else
		vim.notify("Lila: Empty line", vim.log.levels.WARN)
	end
end

---Evaluate visual selection
function M.eval_selection()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end

	local buf = vim.api.nvim_get_current_buf()
	local start_line = vim.fn.line("'<") - 1
	local end_line = vim.fn.line("'>") - 1
	flash_range(buf, start_line, end_line)

	local code = extraction.get_visual_selection()
	if code and code ~= "" then
		session:send(code, { log_input = true })
	else
		vim.notify("Lila: No visual selection", vim.log.levels.WARN)
	end
end

---Evaluate entire buffer
function M.eval_buffer()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end

	local buf = vim.api.nvim_get_current_buf()
	local last = vim.api.nvim_buf_line_count(buf) - 1
	flash_range(buf, 0, last)

	local code = extraction.get_buffer_content()
	if code and code ~= "" then
		session:send(code, { log_input = true })
	else
		vim.notify("Lila: Empty buffer", vim.log.levels.WARN)
	end
end

---Evaluate treesitter node at cursor
function M.eval_node()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end

	local code, context, err = extraction.get_treesitter_node_with_context()

	if err then
		vim.notify("Lila: " .. err, vim.log.levels.WARN)
		return
	end

	if code and code ~= "" then
		if context then
			vim.notify("Lila: Evaluating " .. context, vim.log.levels.INFO)
		end
		session:send(code, { log_input = true })
	else
		vim.notify("Lila: No code extracted from treesitter node", vim.log.levels.WARN)
	end
end

---Start server
function M.start_server()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:start_server(report_server_result)
end

---Stop server
function M.stop_server()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:stop_server(report_server_result)
end

---Restart server
function M.restart_server()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:restart_server(report_server_result)
end

---Toggle server terminal
function M.toggle_server_terminal()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:toggle_server_terminal()
end

---Show server terminal
function M.show_server_terminal()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:show_server_terminal()
end

---Hide server terminal
function M.hide_server_terminal()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:hide_server_terminal()
end

---Connect to the configured address or a user-selected address.
---@param target string|nil
function M.connect(target)
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end

	if target and target ~= "" then
		session:connect_host(target, function(success, err)
			if not success then
				vim.notify("Lila: Failed to connect - " .. (err or "unknown error"), vim.log.levels.ERROR)
			end
		end)
	else
		session:connect_client()
	end
end

---Prompt for an explicit endpoint and connect to it.
function M.connect_host()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end

	vim.ui.input({ prompt = "Lila address (auto, unix:, pipe:, tcp:): ", default = "auto" }, function(input)
		if not input or input == "" then
			return
		end
		M.connect(input)
	end)
end

---Disconnect from server
function M.disconnect()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:disconnect_client()
end

---Show output buffer
function M.show_output()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:show_output()
end

---Toggle output buffer
function M.toggle_output()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:toggle_output()
end

---Hide output buffer
function M.hide_output()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:hide_output()
end

---Clear output buffer
function M.clear_output()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end
	session:clear_output()
end

---Show the selected endpoint and current connection status.
function M.show_status()
	if not session then
		vim.notify("Lila: Not initialized", vim.log.levels.ERROR)
		return
	end

	local function display()
		local status = session:get_status()
		local lines = {
			"Lila status",
			"  Address: " .. (status.resolved_address or status.address),
			"  Client: " .. status.client.state,
			"  Pending: " .. tostring(status.client.pending),
			"  Server: " .. (status.server.enabled and status.server.state or "disabled"),
		}

		if status.client.ping_ms then
			table.insert(lines, string.format("  Ping: %.1f ms", status.client.ping_ms))
		end

		vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
	end

	if session.client:is_connected() then
		session.client:ping(function()
			display()
		end)
	else
		display()
	end
end

---Setup user commands
function M.setup_commands()
	local cmd = vim.api.nvim_create_user_command

	cmd("LilaEvalLine", function()
		M.eval_line()
	end, { desc = "Evaluate current line" })

	cmd("LilaEvalSelection", function()
		M.eval_selection()
	end, { range = true, desc = "Evaluate visual selection" })

	cmd("LilaEvalBuffer", function()
		M.eval_buffer()
	end, { desc = "Evaluate entire buffer" })

	cmd("LilaEvalNode", function()
		M.eval_node()
	end, { desc = "Evaluate treesitter node at cursor" })

	cmd("LilaStartServer", function()
		M.start_server()
	end, { desc = "Start Lila server" })

	cmd("LilaStopServer", function()
		M.stop_server()
	end, { desc = "Stop Lila server" })

	cmd("LilaRestartServer", function()
		M.restart_server()
	end, { desc = "Restart Lila server" })

	cmd("LilaToggleServerTerminal", function()
		M.toggle_server_terminal()
	end, { desc = "Toggle server terminal" })

	cmd("LilaShowServerTerminal", function()
		M.show_server_terminal()
	end, { desc = "Show server terminal" })

	cmd("LilaHideServerTerminal", function()
		M.hide_server_terminal()
	end, { desc = "Hide server terminal" })

	cmd("LilaConnect", function(opts)
		M.connect(opts.args)
	end, { nargs = "?", desc = "Connect to configured or explicit Lila address" })

	cmd("LilaConnectHost", function()
		M.connect_host()
	end, { desc = "Prompt for a MayaFluxHost Lila address" })

	cmd("LilaDisconnect", function()
		M.disconnect()
	end, { desc = "Disconnect from Lila server" })

	cmd("LilaShowOutput", function()
		M.show_output()
	end, { desc = "Show Lila output buffer" })

	cmd("LilaToggleOutput", function()
		M.toggle_output()
	end, { desc = "Toggle Lila output buffer" })

	cmd("LilaHideOutput", function()
		M.hide_output()
	end, { desc = "Hide Lila output buffer" })

	cmd("LilaClearOutput", function()
		M.clear_output()
	end, { desc = "Clear Lila output buffer" })

	cmd("LilaStatus", function()
		M.show_status()
	end, { desc = "Show Lila status" })
end

---Setup default keymaps
function M.setup_keymaps()
	local map = vim.keymap.set

	map("n", "<leader>le", function()
		M.eval_line()
	end, { desc = "Lila: Eval line" })

	map(
		{ "v", "x" },
		"<leader>le",
		"<Esc><Cmd>lua require('lila.commands').eval_selection()<CR>",
		{ desc = "Lila: Eval selection" }
	)

	map("n", "<leader>lb", function()
		M.eval_buffer()
	end, { desc = "Lila: Eval buffer" })

	map("n", "<leader>ln", function()
		M.eval_node()
	end, { desc = "Lila: Eval node" })

	map("n", "<leader>ls", function()
		M.start_server()
	end, { desc = "Lila: Start server" })

	map("n", "<leader>lS", function()
		M.stop_server()
	end, { desc = "Lila: Stop server" })

	map("n", "<leader>lr", function()
		M.restart_server()
	end, { desc = "Lila: Restart server" })

	map("n", "<leader>lt", function()
		M.toggle_server_terminal()
	end, { desc = "Lila: Toggle server terminal" })

	map("n", "<leader>lc", function()
		M.connect()
	end, { desc = "Lila: Connect" })

	map("n", "<leader>lh", function()
		M.connect_host()
	end, { desc = "Lila: Connect to MayaFluxHost" })

	map("n", "<leader>ld", function()
		M.disconnect()
	end, { desc = "Lila: Disconnect" })

	map("n", "<leader>lo", function()
		M.toggle_output()
	end, { desc = "Lila: Toggle output" })

	map("n", "<leader>lx", function()
		M.clear_output()
	end, { desc = "Lila: Clear output" })

	map("n", "<leader>li", function()
		M.show_status()
	end, { desc = "Lila: Show status" })
end

---Main setup function (called from init.lua)
---@param session_instance Session The global session instance
function M.setup(session_instance)
	M.init(session_instance)
	M.setup_commands()
	M.setup_keymaps()
end

return M
