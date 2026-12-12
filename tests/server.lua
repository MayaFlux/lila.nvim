vim.opt.runtimepath:prepend(vim.fn.getcwd())

local server_mod = require("lila.server")
local ready = false
local server = server_mod.new({
	server_path = vim.v.progpath,
	server_args = { "--headless", "-u", "NONE", "-i", "NONE", "-c", 'lua dofile("tests/ready_process.lua")' },
})

server:start(function(ok, err)
	assert(ok, tostring(err))
	ready = true
end)

assert(
	vim.wait(1500, function()
		return ready
	end),
	"server readiness was not detected"
)
assert(server:get_state() == server_mod.State.RUNNING)

local stopped = false
server:stop(function()
	stopped = true
end)
assert(
	vim.wait(1500, function()
		return stopped and server:get_state() == server_mod.State.STOPPED
	end),
	"server did not stop"
)

server:cleanup()
server:_consume_stdout({ "late output", "" })
assert(server.term_buf == nil, "late process output recreated the cleaned buffer")

local missing = server_mod.new({ server_path = "lila-nvim-definitely-missing" })
local failed, failure_reason
missing:start(function(ok, err)
	failed = not ok
	failure_reason = err
end)
assert(failed and failure_reason:find("Failed to start"))

print("server tests passed")
