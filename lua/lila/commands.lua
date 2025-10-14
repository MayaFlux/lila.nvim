local connection = require("lila.connection")
local extraction = require("lila.code_extraction")

local commands = {}

local cmd = vim.api.nvim_create_user_command

function commands.setup()
	cmd("LilaEvalLine", function()
		local code = extraction.get_current_line()
		if code and code ~= "" then
			connection.send_code(code, { log_to_buffer = true })
		end
	end, { desc = "Evaluate current line" })

	cmd("LilaEvalSelection", function()
		local code = extraction.get_visual_selection()
		if code and code ~= "" then
			connection.send_code(code, { log_to_buffer = true })
		else
			vim.notify("Lila: No visual selection", vim.log.levels.WARN)
		end
	end, { range = true, desc = "Evaluate visual selection" })

	cmd("LilaEvalBuffer", function()
		local code = extraction.get_buffer_content()
		connection.send_code(code, { log_to_buffer = true })
	end, { desc = "Evaluate entire buffer" })

	cmd("LilaEvalNode", function()
		local code, err = extraction.get_treesitter_node()
		if err then
			vim.notify("Lila: " .. err, vim.log.levels.WARN)
		elseif code and code ~= "" then
			connection.send_code(code, { log_to_buffer = true })
		else
			vim.notify("Lila: No code extracted from treesitter node", vim.log.levels.WARN)
		end
	end, { desc = "Evaluate treesitter node at cursor" })

	cmd("LilaShowOutput", function()
		connection._create_terminal_buffer()
	end, { desc = "Show Lila output buffer" })

	cmd("LilaConnect", function()
		connection.connect()
	end, { desc = "Show Lila output buffer" })
end

function commands.default_keymaps()
	local map = vim.keymap.set

	map("n", "<leader>le", "<cmd>LilaEvalLine<cr>", { desc = "Eval current line" })

	map({ "v", "x" }, "<leader>le", "<cmd>LilaEvalSelection<cr>", { desc = "Eval visual selection" })

	map("n", "<leader>ls", "<cmd>lua require('lila.connection').launch_server()<cr>", { desc = "Start Lila server" })
	map("n", "<leader>lt", "<cmd>lua require('lila.connection').terminate_server()<cr>", { desc = "Stop Lila server" })
	map("n", "<leader>lr", "<cmd>lua require('lila.connection').restart_server()<cr>", { desc = "Restart Lila server" })

	map("n", "<leader>lb", "<cmd>LilaEvalBuffer<cr>", { desc = "Eval buffer" })
	map("n", "<leader>ln", "<cmd>LilaEvalNode<cr>", { desc = "Eval treesitter node" })
	map("n", "<leader>lo", "<cmd>LilaShowOutput<cr>", { desc = "Show output" })
	map("n", "<leader>lc", "<cmd>LilaConnect<cr>", { desc = "Connect to Lila server" })
end

return commands
