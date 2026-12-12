vim.opt.runtimepath:prepend(vim.fn.getcwd())

local events = {}
local poll = {}

function poll:start(mask, callback)
	self.mask = mask
	self.callback = callback
	return 0
end

function poll:stop()
	table.insert(events, "poll stop")
	return 0
end

function poll:close()
	table.insert(events, "poll close")
end

function poll:is_closing()
	return false
end

local uv = {
	new_socket_poll = function(socket)
		assert(socket == 42)
		return poll
	end,
}

local send_calls = 0
local receive_calls = 0
local api = {
	startup = function()
		table.insert(events, "startup")
		return true
	end,
	socket = function()
		return 42
	end,
	connect = function(_, path)
		assert(path == "C:\\Temp\\mayaflux-lila.sock")
		return false, 10035
	end,
	so_error = function()
		return 0
	end,
	send = function(_, data, offset)
		assert(data == "ping\n")
		send_calls = send_calls + 1
		if send_calls == 1 then
			assert(offset == 1)
			return 2
		elseif send_calls == 2 then
			assert(offset == 3)
			return nil, 10035
		end
		assert(offset == 3)
		return 3
	end,
	recv = function()
		receive_calls = receive_calls + 1
		if receive_calls == 1 then
			return "pong\n"
		end
		return nil, 10035
	end,
	close = function()
		table.insert(events, "socket close")
	end,
	cleanup = function()
		table.insert(events, "cleanup")
	end,
}

local native = require("lila.windows_unix")
local first_native, first_error = native.new()
local second_native, second_error = native.new()
assert((first_native ~= nil) == (second_native ~= nil), "native adapter changed availability after first load")
assert(first_error == second_error, "native WinSock declarations failed on a later connection")

local stream = assert(native.new({ api = api, uv = uv }))

local connected
assert(stream:connect("C:\\Temp\\mayaflux-lila.sock", function(err)
	connected = err or true
end))
assert(poll.mask == "w")

poll.callback(0, "w")
assert(connected == true)

local received
assert(stream:read_start(function(err, data)
	assert(not err, err)
	received = data
end))

local written
assert(stream:write("ping\n", function(err)
	written = err or true
end))
assert(poll.mask == "rw")

poll.callback(0, "w")
assert(written == true and poll.mask == "r")

poll.callback(0, "r")
assert(received == "pong\n")

stream:close()
assert(vim.deep_equal(events, { "startup", "poll stop", "poll stop", "poll close", "socket close", "cleanup" }))
assert(stream:is_closing())

local original_new = native.new
local routed = false
local closed = false
native.new = function()
	routed = true
	return {
		connect = function(_, _, callback)
			callback(nil)
			return true
		end,
		read_start = function()
			return true
		end,
		read_stop = function() end,
		is_closing = function()
			return closed
		end,
		close = function()
			closed = true
		end,
	}
end

local connection = require("lila.connection").new({
	os = "Windows_NT",
	address = { kind = "unix", path = "C:\\Temp\\mayaflux-lila.sock" },
})
local result
connection:connect(function(ok)
	result = ok
end)
assert(vim.wait(100, function()
	return result ~= nil
end))
assert(routed and result == true, "Windows AF_UNIX did not select the native adapter")
connection:disconnect()
assert(closed)
native.new = original_new

print("Windows AF_UNIX adapter tests passed")
