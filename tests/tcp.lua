vim.opt.runtimepath:prepend(vim.fn.getcwd())

local listener = assert(vim.uv.new_tcp())
assert(listener:bind("127.0.0.1", 0))
local port = assert(listener:getsockname()).port

local peer
assert(listener:listen(1, function(err)
	assert(not err, err)
	peer = assert(vim.uv.new_tcp())
	assert(listener:accept(peer))
	peer:read_start(function(read_err, data)
		assert(not read_err, read_err)
		if data then
			peer:write(data)
		end
	end)
end))

local reply
local client = require("lila.connection").new({
	address = { kind = "tcp", host = "127.0.0.1", port = port },
	on_data = function(data)
		reply = data
	end,
})

client:connect(function(ok, err)
	assert(ok, tostring(err))
	client:write("explicit TCP\n")
end, 1000)

assert(
	vim.wait(1200, function()
		return reply ~= nil
	end),
	"explicit TCP exchange did not complete"
)
assert(reply == "explicit TCP\n")

client:disconnect()
peer:close()
listener:close()
print("tcp tests passed")
