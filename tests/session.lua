vim.opt.runtimepath:prepend(vim.fn.getcwd())
local session_mod = require("lila.session")
local host_address

if vim.uv.os_uname().sysname == "Windows_NT" then
	host_address = "unix:C:\\Temp\\mayaflux-host.sock"
else
	host_address = "unix:/tmp/mayaflux-host.sock"
end

local local_session = session_mod.new({ address = "auto", server = { enabled = true } })
local result, reason
local_session:start_server(function(ok, err)
	result, reason = ok, err
end)
assert(result == false and reason:find("explicit TCP"), "local address must never start TCP server")
assert(local_session:get_status().address == "auto")
local_session:cleanup()

local disabled = session_mod.new({ address = "tcp:127.0.0.1:9090", server = { enabled = false } })
disabled:start_server(function(ok, err)
	result, reason = ok, err
end)
assert(result == false and reason:find("disabled"), "standalone server should be disabled by default")
disabled:cleanup()

local configured = session_mod.new({
	address = "tcp:127.0.0.1:9123",
	server = { enabled = true, args = { "-l", "INFO" } },
})
assert(configured:_server_allowed())
assert(vim.deep_equal(configured.server.config.server_args, { "-l", "INFO", "-p", "9123" }))
configured:cleanup()

local invalid_port = session_mod.new({
	address = "tcp:127.0.0.1:9123",
	server = { enabled = true, args = { "-p", "invalid" } },
})
invalid_port:start_server(function(ok, err)
	result, reason = ok, err
end)
assert(result == false and reason:find("port"), "invalid -p argument must be rejected")
invalid_port:cleanup()

local conflicting_port = session_mod.new({
	address = "tcp:127.0.0.1:9123",
	server = { enabled = true, args = { "--port", "9124" } },
})
conflicting_port:start_server(function(ok, err)
	result, reason = ok, err
end)
assert(result == false and reason:find("differs"), "--port mismatch must be rejected")
conflicting_port:cleanup()

local remote = session_mod.new({
	address = "tcp:example.com:9123",
	server = { enabled = true },
})
remote:start_server(function(ok, err)
	result, reason = ok, err
end)
assert(result == false and reason:find("127.0.0.1"), "managed server should require its real bind host")

local managed = session_mod.new({
	address = "tcp:127.0.0.1:9123",
	server = { enabled = true },
})
managed.server.job_id = 42
managed.server.state = "running"

local stopped = false
managed.server.stop = function(_, callback)
	stopped = true
	if callback then
		callback()
	end
end

managed.client.config.address = host_address
managed.client.is_connected = function()
	return true
end
managed.client.disconnect = function()
	error("Host connection was disconnected by standalone server lifecycle")
end

managed:_server_exited(0)
managed:stop_server()
assert(stopped, "a running standalone server must still be stoppable after selecting Host")

managed.server.job_id = nil
managed.server.state = "stopped"
managed.client.is_connected = function()
	return false
end
managed.client.connect = function(_, callback)
	if callback then
		callback(true)
	end
end

local host_reconnected = false
managed:connect_client(function(ok)
	host_reconnected = ok
end)
assert(host_reconnected, "Host reconnect should not try to start TCP standalone server")

local status = managed:get_status()
assert(status.resolved_address == host_address, "status hid the selected Host path")

local untouched = session_mod.new({
	address = "tcp:127.0.0.1:9090",
	auto_connect = false,
})
assert(
	untouched:get_status().resolved_address == "tcp:127.0.0.1:9090",
	"status should resolve its address before the first connection"
)

local switched = session_mod.new({
	address = "tcp:127.0.0.1:9123",
	server = { enabled = true },
})
assert(switched:_server_allowed())
switched.client.config.address = host_address
switched.client.connect = function()
	error("standalone ready signal attempted to reconnect selected Host")
end
switched:_server_ready()
remote:cleanup()

print("session tests passed")
