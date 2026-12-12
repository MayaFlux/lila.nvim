local files = {
	"address",
	"connection",
	"windows_unix",
	"tcp",
	"output",
	"client",
	"client_integration",
	"session",
	"server",
	"commands",
	"plugin",
}

for _, name in ipairs(files) do
	local ok, err = pcall(dofile, "tests/" .. name .. ".lua")
	if not ok then
		print(name .. ": " .. tostring(err))
		vim.cmd("cquit 1")
		return
	end
end

print("all Lila tests passed")
