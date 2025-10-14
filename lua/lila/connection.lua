local uv = vim.uv

local notify = vim.notify

local connection = {
	client = nil,
	session_id = nil,
	buffer_handler = nil,
	config = {},
}

function connection.setup(config)
	vim.print(config)
	connection.config = config
	connection.session_id = config.session_id or tostring(uv.now())
end

function connection.launch_server()
	if connection.server_job_id then
		vim.notify("Lila: Server is already running", vim.log.levels.WARN)
		return
	end

	local buf = vim.api.nvim_create_buf(true, true)
	vim.api.nvim_buf_set_name(buf, "lila-server-output")
	vim.api.nvim_buf_set_option(buf, "filetype", "lila-terminal")

	vim.cmd("botright 10split")
	local win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(win, buf)

	connection.server_job_id = vim.fn.termopen(connection.config.server_path, {
		cwd = vim.fn.getcwd(),
		on_exit = function(job_id, exit_code, event)
			connection.server_job_id = nil
			vim.schedule(function()
				vim.notify(
					"Lila: Server stopped with exit code " .. exit_code,
					exit_code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR
				)
			end)
		end,
	})

	connection.buffer_handle = buf
	vim.notify("Lila: Server started in terminal buffer", vim.log.levels.INFO)
end

function connection.connect()
	if not connection.server_job_id then
		connection.launch_server()
		vim.wait(2000, function()
			return connection.server_job_id ~= nil
		end)
	end

	if connection.client then
		return true
	end

	local client = uv.new_tcp()

	client:connect(connection.config.host, connection.config.port, function(err)
		if err then
			notify("Lila: Failed to connect to server: " .. err, vim.log.levels.ERROR)
			return
		end

		connection.client = client
		connection._setup_session()
		connection._start_reading()

		notify("Lila: Connected to server", vim.log.levels.INFO)
	end)

	return true
end

function connection._setup_session()
	if not connection.client then
		notify("Lila: No active connection to server", vim.log.levels.ERROR)
		return
	end

	local msg = string.format("@session %s\n", connection.session_id)
	connection.client:write(msg)
end

function connection.send_code(code, opts)
	opts = opts or {}

	if not connection.client then
		notify("Lila: No active connection to server", vim.log.levels.ERROR)
		return false
	end

	connection.client:write(code .. "\n")

	if opts.log_to_buffer and connection.buffer_handle then
		connection._append_to_buffer(">>> " .. code)
	end

	return true
end

function connection._start_reading()
	if not connection.client then
		notify("Lila: No active connection to server", vim.log.levels.ERROR)
		return
	end

	connection.client:read_start(function(err, chunk)
		if err then
			notify("Lila: Error reading from server: " .. err, vim.log.levels.ERROR)
			connection.client:close()
			connection.client = nil
			return
		end

		if chunk then
			connection._handle_response(chunk)
			--[[ else
			notify("Lila: Server closed the connection", vim.log.levels.WARN)
			connection.client:close()
			connection.client = nil ]]
		end
	end)
end

function connection._handle_response(data)
	local ok, response = pcall(vim.json.decode, data)
	if not ok then
		connection._append_to_buffer(data)
		return
	end

	if response.status == "error" then
		notify("Lila: " .. response.message, vim.log.levels.ERROR)
	else
		connection._append_to_buffer(vim.inspect(response))
	end
end

function connection._append_to_buffer(text)
	vim.schedule(function()
		if not connection.buffer_handle or not vim.api.nvim_buf_is_valid(connection.buffer_handle) then
			connection._create_terminal_buffer()
			return
		end

		local lines = vim.split(text, "\n")
		vim.api.nvim_buf_set_lines(connection.buffer_handle, -1, -1, false, lines)

		local found = false
		for _, win in ipairs(vim.api.nvim_list_wins()) do
			if vim.api.nvim_win_get_buf(win) == connection.buffer_handle then
				found = true
				break
			end
		end

		if not found then
			local current_win = vim.api.nvim_get_current_win()
			vim.cmd("botright 10split")
			vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), connection.buffer_handle)
			vim.api.nvim_set_current_win(current_win)
		end
	end)
end

function connection._create_terminal_buffer()
	vim.schedule(function()
		if connection.buffer_handle and vim.api.nvim_buf_is_valid(connection.buffer_handle) then
			local existing_bufname = vim.api.nvim_buf_get_name(connection.buffer_handle)
			if existing_bufname ~= "lila-eval-output" then
				vim.api.nvim_buf_set_name(connection.buffer_handle, "lila-eval-output")
			end
			return
		end

		local buf = vim.api.nvim_create_buf(false, true)
		vim.api.nvim_buf_set_name(buf, "lila-eval-output")
		vim.api.nvim_buf_set_option(buf, "filetype", "lila-output")

		vim.api.nvim_buf_set_option(buf, "buftype", "nofile")
		vim.api.nvim_buf_set_option(buf, "swapfile", false)
		vim.api.nvim_buf_set_option(buf, "bufhidden", "hide")
		vim.api.nvim_buf_set_option(buf, "buflisted", true)

		connection.buffer_handle = buf

		local current_win = vim.api.nvim_get_current_win()
		vim.cmd("botright 10split")
		vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), buf)
		vim.api.nvim_set_current_win(current_win)
	end)
end

return connection
