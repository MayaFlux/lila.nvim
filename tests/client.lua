vim.opt.runtimepath:prepend(vim.fn.getcwd())

local original_notify = vim.notify
local notifications = {}
vim.notify = function(message)
	table.insert(notifications, message)
end

local client_mod = require("lila.client")

local replies, sent = {}, {}
local client = client_mod.new({
	on_response = function(reply)
		table.insert(replies, reply)
	end,
})
client.conn = {
	is_connected = function()
		return true
	end,
	disconnect = function() end,
	write = function(_, data, callback)
		table.insert(sent, data)
		if callback then
			callback(true)
		end
	end,
}

client:send("int a = 1;", { log_input = false })
client:send("invalid;", { log_input = false })
assert(#sent == 2 and sent[1] == "int a = 1;\n" and sent[2] == "invalid;\n")
client:_handle_data('\n{"status":"error",')
assert(#replies == 1 and replies[1].status == "success", "empty line is one success reply")
client:_handle_data('"message":"bad"}\n')
assert(#replies == 2 and replies[2].message == "bad", "split JSON reply was lost")
assert(notifications[1] == "Lila: bad")
assert(client:get_pending_count() == 0)

client:send("next;", { log_input = false })
client:_handle_data("plain result\n")
assert(#replies == 3 and replies[3].status == "raw" and replies[3].data == "plain result")

client:send("first;", {
	log_input = false,
	callback = function()
		client:send("retry;", { log_input = false })
	end,
})
client:_fail_pending("retry requested")
assert(client:get_pending_count() == 1, "reentrant retry was cleared with failed requests")
assert(sent[#sent] == "retry;\n")
client:_handle_data("\n")

client:cleanup()
vim.wait(30)
assert(vim.fn.bufnr("lila-output") == -1, "cleanup allowed a scheduled callback to recreate output")
vim.notify = original_notify
print("client tests passed")
