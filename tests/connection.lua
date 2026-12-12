vim.opt.runtimepath:prepend(vim.fn.getcwd())
local connection = require("lila.connection")

local windows = vim.uv.os_uname().sysname == "Windows_NT"
local path
if windows then
	path = "\\\\.\\pipe\\lila-nvim-connection-test-" .. tostring(vim.uv.os_getpid())
else
	path = vim.fn.tempname() .. ".sock"
end
local server = assert(vim.uv.new_pipe(false))
assert(server:bind(path))
local peer
local received = {}
assert(server:listen(8, function(err)
	assert(not err, err)
	peer = assert(vim.uv.new_pipe(false))
	assert(server:accept(peer))
	peer:read_start(function(read_err, data)
		assert(not read_err, read_err)
		if data then
			table.insert(received, data)
			peer:write('\n{"status":"success"}\n')
		end
	end)
end))

local chunks, states, connected = {}, {}, nil
local client = connection.new({
	address = { kind = windows and "pipe" or "unix", path = path },
	on_data = function(data)
		table.insert(chunks, data)
	end,
	on_state_change = function(state)
		table.insert(states, state)
	end,
})
client:connect(function(ok, err)
	connected = ok or err
end, 1000)
assert(
	vim.wait(1200, function()
		return connected ~= nil
	end),
	"connect timed out"
)
assert(connected == true, tostring(connected))
client:write("hello\n")
assert(
	vim.wait(1200, function()
		return #received > 0 and #chunks > 0
	end),
	"no data exchanged"
)
assert(table.concat(received) == "hello\n")
assert(table.concat(chunks) == '\n{"status":"success"}\n')
assert(client:is_connected())
client:disconnect()
assert(client:get_state() == connection.State.DISCONNECTED)
assert(vim.wait(1200, function()
	return states[#states] == connection.State.DISCONNECTED
end))
peer:close()
server:close()
if not windows then
	vim.uv.fs_unlink(path)
end
print("connection tests passed")
