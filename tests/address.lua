vim.opt.runtimepath:prepend(vim.fn.getcwd())

local address = require("lila.address")

local function eq(actual, expected)
	assert(vim.deep_equal(actual, expected), vim.inspect(actual) .. " ~= " .. vim.inspect(expected))
end

local function options(os)
	return {
		os = os,
		getenv = function(name)
			return ({ XDG_RUNTIME_DIR = "/run/lila", TMPDIR = "/tmp/lila", TEMP = "C:\\Temp" })[name]
		end,
		is_dir = function(path)
			return path == "/run/lila" or path == "/tmp/lila" or path == "C:\\Temp"
		end,
		euid = function()
			return 1000
		end,
	}
end

local linux = assert(address.resolve("auto", options("Linux")))
eq(linux, { kind = "unix", path = "/run/lila/mayaflux-lila.sock", display = "unix:/run/lila/mayaflux-lila.sock" })

local fallback = options("Linux")
fallback.getenv = function()
	return nil
end
fallback.is_dir = function(path)
	return path == "/run/user/1000"
end
eq(
	assert(address.resolve("auto", fallback)),
	{ kind = "unix", path = "/run/user/1000/mayaflux-lila.sock", display = "unix:/run/user/1000/mayaflux-lila.sock" }
)

local mac = assert(address.resolve("auto", options("Darwin")))
eq(mac, { kind = "unix", path = "/tmp/lila/mayaflux-lila.sock", display = "unix:/tmp/lila/mayaflux-lila.sock" })

local windows = assert(address.resolve("auto", options("Windows_NT")))
eq(
	windows,
	{ kind = "unix", path = "C:\\Temp\\mayaflux-lila.sock", display = "unix:C:\\Temp\\mayaflux-lila.sock" }
)

local windows_fallback = options("Windows_NT")
windows_fallback.getenv = function(name)
	return ({ TEMP = "C:\\Missing", TMP = "D:\\Runtime", XDG_RUNTIME_DIR = "E:\\Ignored" })[name]
end
windows_fallback.is_dir = function(path)
	return path == "D:\\Runtime" or path == "E:\\Ignored"
end
eq(
	assert(address.resolve("auto", windows_fallback)),
	{ kind = "unix", path = "D:\\Runtime\\mayaflux-lila.sock", display = "unix:D:\\Runtime\\mayaflux-lila.sock" }
)

windows_fallback.is_dir = function()
	return false
end
local missing_runtime, runtime_error = address.resolve("auto", windows_fallback)
assert(missing_runtime == nil, "missing Windows runtime directory must not select another transport")
assert(runtime_error == "No Lila runtime directory exists")

eq(
	assert(address.resolve("pipe:custom", options("Windows_NT"))),
	{ kind = "pipe", path = "\\\\.\\pipe\\custom", display = "pipe:\\\\.\\pipe\\custom" }
)
eq(
	assert(address.resolve("unix:C:\\Temp\\session.sock", options("Windows_NT"))),
	{ kind = "unix", path = "C:\\Temp\\session.sock", display = "unix:C:\\Temp\\session.sock" }
)
eq(
	assert(address.resolve("unix:auto", options("Windows_NT"))),
	{ kind = "unix", path = "C:\\Temp\\mayaflux-lila.sock", display = "unix:C:\\Temp\\mayaflux-lila.sock" }
)
eq(
	assert(address.resolve("tcp:[::1]:9090", options("Windows_NT"))),
	{ kind = "tcp", host = "::1", port = 9090, display = "tcp:[::1]:9090" }
)

for _, input in ipairs({ "tcp:host:0", "tcp:host:65536", "tcp:host:abc", "tcp:::1:9090", "unix:relative", "pipe:" }) do
	assert(address.resolve(input, options("Linux")) == nil, input .. " should fail")
end
assert(address.resolve("unix:relative.sock", options("Windows_NT")) == nil)
assert(address.resolve("pipe:custom", options("Linux")) == nil)

print("address tests passed")
