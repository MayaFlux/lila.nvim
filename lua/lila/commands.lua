local connection = require("lila.connection")
local extraction = require("lila.code_extraction")

local commands = {}

function commands.setup()
	vim.api.nvim_create_user_command("LilaEvalLine", function()
		local code = extraction.get_current_line()
		if code and code ~= "" then
			vim.notify(code, vim.log.levels.INFO)
			connection.send_code(code, { log_to_buffer = true })
		end
	end, { desc = "Evaluate current line" })

	vim.api.nvim_create_user_command("LilaEvalSelection", function()
		local code = extraction.get_visual_selection()
		if code and code ~= "" then
			vim.notify(code, vim.log.levels.INFO)
			connection.send_code(code, { log_to_buffer = true })
		else
			vim.notify("Lila: No visual selection", vim.log.levels.WARN)
		end
	end, { range = true, desc = "Evaluate visual selection" })

	vim.api.nvim_create_user_command("LilaEvalBuffer", function()
		local code = extraction.get_buffer_content()
		connection.send_code(code, { log_to_buffer = true })
	end, { desc = "Evaluate entire buffer" })

	vim.api.nvim_create_user_command("LilaEvalNode", function()
		local code, err = extraction.get_treesitter_node()
		if err then
			vim.notify("Lila: " .. err, vim.log.levels.WARN)
		elseif code and code ~= "" then
			vim.notify(code, vim.log.levels.INFO)
			connection.send_code(code, { log_to_buffer = true })
		else
			vim.notify("Lila: No code extracted from treesitter node", vim.log.levels.WARN)
		end
	end, { desc = "Evaluate treesitter node at cursor" })

	vim.api.nvim_create_user_command("LilaShowOutput", function()
		connection._create_terminal_buffer()
	end, { desc = "Show Lila output buffer" })

	vim.api.nvim_create_user_command("LilaConnect", function()
		connection.connect()
	end, { desc = "Show Lila output buffer" })

	function commands.default_keymaps()
		local keymaps = {
			{ "n", "<leader>le", "<cmd>LilaEvalLine<cr>", "Eval current line" },
			{ { "v", "x" }, "<leader>le", "<cmd>LilaEvalSelection<cr>", "Eval visual selection" },
			{ "n", "<leader>lb", "<cmd>LilaEvalBuffer<cr>", "Eval buffer" },
			{ "n", "<leader>ln", "<cmd>LilaEvalNode<cr>", "Eval treesitter node" },
			{ "n", "<leader>lo", "<cmd>LilaShowOutput<cr>", "Show output" },
			{ "n", "<leader>lc", "<cmd>LilaConnect<cr>", "Connect to server" },
		}

		for _, km in ipairs(keymaps) do
			vim.keymap.set(km[1], km[2], km[3], { desc = km[4] })
		end
	end
end

return commands
