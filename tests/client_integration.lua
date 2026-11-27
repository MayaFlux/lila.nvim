vim.opt.runtimepath:prepend(vim.fn.getcwd())

local windows = vim.uv.os_uname().sysname == "Windows_NT"
local path
local endpoint
if windows then
	path = "\\\\.\\pipe\\lila-nvim-client-test-" .. tostring(vim.uv.os_getpid())
	endpoint = "pipe:" .. path
else
	path = vim.fn.tempname() .. ".sock"
	endpoint = "unix:" .. path
end
local listener = assert(vim.uv.new_pipe(false))
assert(listener:bind(path))

local peer
local requests = ""
assert(listener:listen(1, function(err)
	assert(not err, err)
	peer = assert(vim.uv.new_pipe(false))
	assert(listener:accept(peer))

	peer:read_start(function(read_err, chunk)
		assert(not read_err, read_err)
		if not chunk then
			return
		end

		requests = requests .. chunk
		if requests:find("@session ", 1, true) and requests:find("int answer = 42;", 1, true) then
			peer:write('{"status":"success","message":"session"}\n\n', function(write_err)
				assert(not write_err, write_err)
				peer:close()
			end)
		end
	end)
end))

local client = require("lila.client").new({ address = endpoint })
local reply
client:send("int answer = 42;", {
	ensure_connected = true,
	log_input = false,
	callback = function(value)
		reply = value
	end,
})

assert(
	vim.wait(1500, function()
		return reply ~= nil
	end),
	"evaluation reply was lost before EOF"
)
assert(reply.status == "success", vim.inspect(reply))

client:cleanup()
listener:close()
if not windows then
	vim.uv.fs_unlink(path)
end
print("client integration tests passed")
