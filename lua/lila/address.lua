---Resolve Lila endpoint names without opening a network connection.
---@module 'lila.address'

local uv = vim.uv

local M = {}
local pipe_prefix = "\\\\.\\pipe\\"

---@class LilaAddress
---@field kind 'unix'|'pipe'|'tcp' Transport type
---@field path string|nil Unix socket path or Windows named pipe path
---@field host string|nil Explicit TCP host
---@field port number|nil Explicit TCP port
---@field display string Human-readable resolved endpoint

---Return whether a socket path is absolute on its operating system.
---@param path string
---@param os string
---@return boolean
local function absolute(path, os)
	if os == "Windows_NT" then
		return path:match("^%a:[/\\]") ~= nil or path:match("^\\\\[^\\]+\\[^\\]+") ~= nil
	end

	return path:sub(1, 1) == "/"
end

---Reject empty endpoint components and control characters.
---@param value any
---@return boolean
local function valid_text(value)
	return type(value) == "string" and value ~= "" and not value:find("[%c]")
end

---Find the runtime socket path using MayaFlux's directory order.
---@param os string
---@param opts table
---@return string|nil, string|nil
local function unix_default(os, opts)
	local getenv = opts.getenv or function(name)
		return vim.env[name]
	end
	local is_dir = opts.is_dir
		or function(path)
			local stat = uv.fs_stat(path)
			return stat and stat.type == "directory"
		end
	local candidates = {}
	if os == "Darwin" then
		candidates[1] = getenv("TMPDIR")
	elseif os == "Windows_NT" then
		candidates[1] = getenv("TEMP")
		candidates[2] = getenv("TMP")
	else
		local euid
		if opts.euid then
			euid = opts.euid()
		else
			euid = uv.os_get_passwd().uid
		end

		candidates[1] = getenv("XDG_RUNTIME_DIR")
		candidates[2] = "/run/user/" .. tostring(euid)
	end

	local count = os == "Darwin" and 1 or 2
	for index = 1, count do
		local path = candidates[index]
		if valid_text(path) and absolute(path, os) and is_dir(path) then
			if os == "Windows_NT" then
				return path:gsub("[/\\]+$", "") .. "\\mayaflux-lila.sock"
			end

			return path:gsub("/+$", "") .. "/mayaflux-lila.sock"
		end
	end

	return nil, "No Lila runtime directory exists"
end

---Resolve an explicit address or the OS-specific local default.
---@param input string|nil
---@param opts table|nil Test overrides for OS, environment, directory checks, and effective UID
---@return LilaAddress|nil resolved
---@return string|nil error_message
function M.resolve(input, opts)
	opts = opts or {}
	local os = opts.os or uv.os_uname().sysname
	input = input or "auto"
	if input == "auto" then
		if os == "Windows_NT" then
			local path = pipe_prefix .. "mayaflux-lila"
			return { kind = "pipe", path = path, display = "pipe:" .. path }
		end

		local path, err = unix_default(os, opts)
		if not path then
			return nil, err
		end

		return { kind = "unix", path = path, display = "unix:" .. path }
	end

	if type(input) ~= "string" then
		return nil, "Address must be a string"
	end

	local kind, value = input:match("^(%a+):(.*)$")
	if kind == "unix" then
		if value == "auto" then
			local path, err = unix_default(os, opts)
			if not path then
				return nil, err
			end

			return { kind = "unix", path = path, display = "unix:" .. path }
		end

		if not valid_text(value) or not absolute(value, os) then
			return nil, "unix: requires an absolute path"
		end

		return { kind = "unix", path = value, display = input }
	elseif kind == "pipe" then
		if os ~= "Windows_NT" then
			return nil, "pipe: is only available on Windows"
		end

		if not valid_text(value) then
			return nil, "Invalid Windows pipe name"
		end

		if value:sub(1, #pipe_prefix) == pipe_prefix then
			local name = value:sub(#pipe_prefix + 1)
			if not valid_text(name) or name:find("[\\/:]") then
				return nil, "Invalid Windows pipe name"
			end
		elseif value:find("[\\/:]") then
			return nil, "Invalid Windows pipe name"
		else
			value = pipe_prefix .. value
		end

		return { kind = "pipe", path = value, display = "pipe:" .. value }
	elseif kind == "tcp" then
		local host, port = value:match("^%[([^%]]+)%]:(%d+)$")
		if not host then
			host, port = value:match("^([^:]+):(%d+)$")
		end

		port = tonumber(port)
		if not valid_text(host) or not port or port < 1 or port > 65535 then
			return nil, "Invalid TCP address; use tcp:host:port or tcp:[IPv6]:port"
		end

		return { kind = "tcp", host = host, port = port, display = input }
	end

	return nil, "Unknown address; use auto, unix:, pipe:, or tcp:"
end

return M
