local extraction = {}

function extraction.get_current_line()
	return vim.api.nvim_get_current_line()
end

function extraction.get_visual_selection()
	local start_pos = vim.api.nvim_buf_get_mark(0, "<")
	local end_pos = vim.api.nvim_buf_get_mark(0, ">")
	local lines = vim.api.nvim_buf_get_lines(0, start_pos[1] - 1, end_pos[1], false)
	return table.concat(lines, "\n")
end

function extraction.get_buffer_content()
	return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

function extraction.get_treesitter_node()
	local node_opts = {
		bufnr = vim.api.nvim_get_current_buf(),
		pos = vim.api.nvim_win_get_cursor(0),
		ignore_injections = false,
		include_anonymous = true,
	}
	local node = vim.treesitter.get_node(node_opts)

	if not node then
		return nil, "No Treesitter node found at the cursor position."
	end

	local start_row, start_col, end_row, end_col = node:range()
	local lines = vim.api.nvim_buf_get_lines(0, start_row, end_row + 1, false)
	if #lines == 0 then
		return nil, "No lines found for the Treesitter node."
	end

	if #lines == 1 then
		lines[1] = string.sub(lines[1], start_col + 1, end_col)
	else
		lines[1] = string.sub(lines[1], start_col + 1)
		lines[#lines] = string.sub(lines[#lines], 1, end_col)
	end

	return table.concat(lines, "\n")
end

return extraction
