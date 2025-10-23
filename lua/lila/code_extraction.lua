local M = {}

---Get the current line
---@return string
function M.get_current_line()
	return vim.api.nvim_get_current_line()
end

---Get visual selection
---@return string
function M.get_visual_selection()
	local start_pos = vim.api.nvim_buf_get_mark(0, "<")
	local end_pos = vim.api.nvim_buf_get_mark(0, ">")
	local lines = vim.api.nvim_buf_get_lines(0, start_pos[1] - 1, end_pos[1], false)

	return table.concat(lines, "\n")
end

---Get entire buffer content
---@return string
function M.get_buffer_content()
	return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

---Node types that represent complete, executable units
---These are the types we want to extract as meaningful code blocks
local EXECUTABLE_NODE_TYPES = {
	-- Functions
	"function_definition",
	"function_declaration",
	"method_definition",
	"arrow_function",
	"function_expression",
	"lambda",

	-- Statements
	"expression_statement",
	"return_statement",
	"if_statement",
	"while_statement",
	"for_statement",
	"for_in_statement",
	"for_of_statement",
	"switch_statement",
	"try_statement",
	"throw_statement",

	-- Declarations
	"variable_declaration",
	"lexical_declaration",
	"const_declaration",
	"let_declaration",
	"class_declaration",

	-- Blocks
	"block",
	"statement_block",

	-- Assignments and calls
	"assignment_expression",
	"call_expression",
	"method_call",

	-- Misc
	"program",
	"source_file",
}

---Check if a node type is an executable unit
---@param node_type string
---@return boolean
local function is_executable_node(node_type)
	for _, exec_type in ipairs(EXECUTABLE_NODE_TYPES) do
		if node_type == exec_type then
			return true
		end
	end
	return false
end

---Get text from a node
---@param node userdata Treesitter node
---@return string
local function get_node_text(node)
	local start_row, start_col, end_row, end_col = node:range()
	local lines = vim.api.nvim_buf_get_lines(0, start_row, end_row + 1, false)

	if #lines == 0 then
		return ""
	end

	if #lines == 1 then
		lines[1] = string.sub(lines[1], start_col + 1, end_col)
	else
		lines[1] = string.sub(lines[1], start_col + 1)
		lines[#lines] = string.sub(lines[#lines], 1, end_col)
	end

	return table.concat(lines, "\n")
end

---Find the closest executable ancestor node
---@param node userdata Starting treesitter node
---@return userdata|nil node The executable node found
---@return string|nil node_type The type of the node
local function find_executable_ancestor(node)
	local current = node

	while current do
		local node_type = current:type()

		if is_executable_node(node_type) then
			return current, node_type
		end

		current = current:parent()
	end

	return nil, nil
end

---Get the smallest complete executable unit at cursor
---This finds the most meaningful code block containing the cursor:
---  - If inside a function, get the whole function
---  - If inside a statement, get the whole statement
---  - If inside an expression, get the complete expression
---@return string|nil code The extracted code
---@return string|nil error Error message if failed
function M.get_treesitter_node()
	-- Check if treesitter is available
	local has_ts, _ = pcall(require, "nvim-treesitter")
	if not has_ts then
		return nil, "Treesitter not available"
	end

	-- Get node at cursor
	local node_opts = {
		bufnr = vim.api.nvim_get_current_buf(),
		pos = vim.api.nvim_win_get_cursor(0),
		ignore_injections = false,
	}

	local node = vim.treesitter.get_node(node_opts)

	if not node then
		return nil, "No treesitter node found at cursor position"
	end

	-- Find the closest executable ancestor
	local exec_node, node_type = find_executable_ancestor(node)

	if not exec_node then
		-- Fallback: if we can't find an executable node, just get the current node
		-- This handles edge cases like being in whitespace or comments
		local text = get_node_text(node)
		if text and text ~= "" then
			return text, nil
		end
		return nil, "Could not find executable code block at cursor"
	end

	-- Extract the text from the executable node
	local code = get_node_text(exec_node)

	if not code or code == "" then
		return nil, "No code extracted from node type: " .. (node_type or "unknown")
	end

	return code, nil
end

---Get treesitter node with context about what was extracted
---@return string|nil code The extracted code
---@return string|nil context Description of what was extracted (e.g., "function", "statement")
---@return string|nil error Error message if failed
function M.get_treesitter_node_with_context()
	local has_ts, _ = pcall(require, "nvim-treesitter")
	if not has_ts then
		return nil, nil, "Treesitter not available"
	end

	local node_opts = {
		bufnr = vim.api.nvim_get_current_buf(),
		pos = vim.api.nvim_win_get_cursor(0),
		ignore_injections = false,
	}

	local node = vim.treesitter.get_node(node_opts)

	if not node then
		return nil, nil, "No treesitter node found at cursor position"
	end

	local exec_node, node_type = find_executable_ancestor(node)

	if not exec_node then
		local text = get_node_text(node)
		if text and text ~= "" then
			return text, node:type(), nil
		end
		return nil, nil, "Could not find executable code block at cursor"
	end

	local code = get_node_text(exec_node)

	if not code or code == "" then
		return nil, nil, "No code extracted from node type: " .. (node_type or "unknown")
	end

	-- Format context message
	local context = node_type:gsub("_", " ")

	return code, context, nil
end

---Add custom executable node types for specific languages
---This allows extending the list of what's considered "executable"
---@param node_types table List of node type strings to add
function M.add_executable_node_types(node_types)
	for _, node_type in ipairs(node_types) do
		table.insert(EXECUTABLE_NODE_TYPES, node_type)
	end
end

---Get all executable node types (for debugging/inspection)
---@return table List of executable node types
function M.get_executable_node_types()
	return vim.deepcopy(EXECUTABLE_NODE_TYPES)
end

return M
