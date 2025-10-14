local uv = vim.uv
local notify = vim.notify

local connection = {
	client = nil,
	session_id = nil,
	term_handle = nil,
	term_win = nil,
	server_job_id = nil,
	config = nil,
	is_connecting = false,
	output_handle = nil,
}

function connection.setup(config)
	connection.config = config
	connection.session_id = config.session_id or tostring(uv.now())

	vim.api.nvim_create_autocmd("VimLeave", {
		callback = function()
			if connection.server_job_id then
				connection.terminate_server()
			end
		end,
	})
end

function connection._setup_session()
	if not connection.client then
		return
	end
	local msg = string.format("@session %s\n", connection.session_id)
	connection.client:write(msg)
end

function connection._start_reading()
	connection.client:read_start(function(err, data)
		if err then
			notify("Lila: Connection error - " .. err, vim.log.levels.ERROR)
			connection.client = nil
			return
		end

		if data then
			connection._handle_response(data)
		end
	end)
end

function connection.launch_server()
	if connection.server_job_id then
		notify("Lila: Server is already running", vim.log.levels.WARN)
		return true
	end

	local cur_win = vim.api.nvim_get_current_win()

	local buf = vim.api.nvim_create_buf(true, true)
	vim.api.nvim_buf_set_name(buf, "lila-server-output")
	vim.api.nvim_set_option_value("filetype", "lila-terminal", { buf = buf })

	connection.term_win = vim.api.nvim_open_win(buf, true, {
		vertical = true,
	})

	connection.server_job_id = vim.fn.jobstart(connection.config.server_path, {
		cwd = vim.fn.getcwd(),
		term = true,
		on_stdout = function(_, data, _)
			for _, line in ipairs(data) do
				if line:match("LILA_SERVER_READY") then
					vim.schedule(function()
						notify("Lila: Server ready!", vim.log.levels.INFO)
					end)
				end
			end
		end,
		on_exit = function(_, exit_code, _)
			connection.server_job_id = nil
			vim.schedule(function()
				local msg = "Lila: Server stopped"
				if exit_code ~= 0 then
					msg = msg .. " with exit code " .. exit_code
				end
				notify(msg, exit_code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR)
			end)
		end,
	})

	vim.api.nvim_set_current_win(cur_win)
	connection.term_handle = buf

	return true
end

function connection.connect(callback)
	if connection.client then
		if callback then
			callback(true)
		end
		return true
	end

	if not connection.server_job_id and connection.config.auto_start_server then
		local success = connection.launch_server()
		if success then
			connection._wait_connect(callback)
		else
			if callback then
				callback(false)
			end
		end
	else
		connection._wait_connect(callback)
	end
end

function connection._wait_connect(callback)
	local client = uv.new_tcp()

	client:connect("127.0.0.1", connection.config.port, function(err)
		if err then
			vim.schedule(function()
				notify("Lila: Failed to connect - " .. err, vim.log.levels.ERROR)
				if callback then
					callback(false)
				end
			end)
			return
		end

		connection.client = client
		connection._setup_session()
		connection._start_reading()
		vim.schedule(function()
			notify("Lila: Connected to server", vim.log.levels.INFO)
			if callback then
				callback(true)
			end
		end)
	end)
end

function connection.terminate_server()
	if not connection.server_job_id then
		notify("Lila: Server is not running", vim.log.levels.WARN)
		return
	end

	vim.fn.jobstop(connection.server_job_id)
	connection.server_job_id = nil
	notify("Lila: Server terminated", vim.log.levels.INFO)
end

function connection.send_code(code, opts)
	opts = opts or {}

	if connection.client then
		connection.client:write(code .. "\n")

		if opts.log_to_buffer and connection.output_handle then
			connection._append_to_buffer(">>> " .. code)
		end
		return true
	end

	connection.connect(function(success)
		if success then
			connection.client:write(code .. "\n")

			if opts.log_to_buffer and connection.output_handle then
				connection._append_to_buffer(">>> " .. code)
			end
		else
			notify("Lila: Failed to connect to server", vim.log.levels.ERROR)
		end
	end)

	return true
end

function connection._handle_response(data)
	if not data or data == "" then
		return
	end

	local ok, response = pcall(vim.json.decode, data)
	if not ok then
		connection._append_to_buffer("<<< " .. data)
		return
	end

	if response.status == "success" then
		if connection.config.log_to_buffer then
			connection._append_to_buffer("<<< Success: " .. (response.message or "Code executed"))
		end
	elseif response.status == "error" then
		local error_msg = response.message or "Unknown error"
		notify("Lila: " .. error_msg, vim.log.levels.ERROR)
		if connection.config.log_to_buffer then
			connection._append_to_buffer("<<< ERROR: " .. error_msg)
		end
	else
		if response.result then
			connection._append_to_buffer("<<< Result: " .. tostring(response.result))
		end
	end
end

function connection._append_to_buffer(text)
	vim.schedule(function()
		if not connection.output_handle or not vim.api.nvim_buf_is_valid(connection.output_handle) then
			local buf = vim.api.nvim_create_buf(true, true)
			vim.api.nvim_buf_set_name(buf, "lila-eval-log")
			vim.api.nvim_set_option_value("filetype", "text", { buf = buf })
			vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
			vim.api.nvim_set_option_value("swapfile", false, { buf = buf })

			connection.output_handle = buf
		end

		if connection.output_handle and vim.api.nvim_buf_is_valid(connection.output_handle) then
			local lines = vim.split(text, "\n")
			vim.api.nvim_buf_set_lines(connection.output_handle, -1, -1, false, lines)
		end
	end)
end

function connection.is_server_running()
	return connection.server_job_id ~= nil
end

function connection.restart_server()
	if connection.server_job_id then
		connection.terminate_server()
		vim.wait(1000)
	end
	return connection.launch_server()
end

return {
	setup = connection.setup,
	connect = connection.connect,
	launch_server = connection.launch_server,
	terminate_server = connection.terminate_server,
	restart_server = connection.restart_server,
	is_server_running = connection.is_server_running,
	send_code = connection.send_code,
	_create_terminal_buffer = connection._create_terminal_buffer,
}
