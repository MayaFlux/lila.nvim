---Adapt a Windows AF_UNIX Winsock socket to the libuv stream methods used by Lila.
---@module 'lila.windows_unix'

local M = {}

local would_block = 10035
local in_progress = 10036
local already_connecting = 10037
local cached_native_api

---@class LilaWindowsUnixStream
---@field api table Winsock operations
---@field uv table Neovim libuv binding
---@field socket number|cdata|nil Windows socket descriptor
---@field poll userdata|table|nil Libuv socket readiness watcher
---@field started boolean Whether WSAStartup succeeded
---@field connecting boolean Whether connect is in progress
---@field connected boolean Whether the socket is connected
---@field closed boolean Whether resources were released
---@field connect_callback function|nil
---@field read_callback function|nil
---@field writes table[] Pending writes and their callbacks
local Stream = {}
Stream.__index = Stream

---Describe a Winsock failure without conflating it with a TCP address.
---@param code number|string|nil
---@return string
local function socket_error(code)
	return "Windows AF_UNIX socket error " .. tostring(code)
end

---Create the WinSock calls only when a Windows AF_UNIX connection is requested.
---@return table|nil api
---@return string|nil error_message
local function native_api()
	if cached_native_api then
		return cached_native_api
	end

	local loaded, ffi = pcall(require, "ffi")
	if not loaded then
		return nil, "Windows AF_UNIX requires a Neovim build with LuaJIT FFI"
	end

	local defined, definition_error = pcall(
		ffi.cdef,
		[[
		typedef struct {
			unsigned short sun_family;
			char sun_path[108];
		} LilaWindowsSockaddrUn;

		int __stdcall WSAStartup(unsigned short version, void *data);
		int __stdcall WSACleanup(void);
		int __stdcall WSAGetLastError(void);
		uintptr_t __stdcall socket(int family, int type, int protocol);
		int __stdcall closesocket(uintptr_t descriptor);
		int __stdcall connect(uintptr_t descriptor, const void *address, int length);
		int __stdcall getsockopt(uintptr_t descriptor, int level, int option, char *value, int *length);
		int __stdcall send(uintptr_t descriptor, const char *data, int length, int flags);
		int __stdcall recv(uintptr_t descriptor, char *data, int length, int flags);
	]]
	)
	if not defined then
		return nil, tostring(definition_error)
	end

	local found, winsock = pcall(ffi.load, "Ws2_32")
	if not found then
		return nil, tostring(winsock)
	end

	local invalid_socket = ffi.cast("uintptr_t", -1)

	cached_native_api = {
		startup = function()
			local data = ffi.new("uint8_t[512]")
			local code = winsock.WSAStartup(0x0202, data)
			return code == 0, code
		end,
		cleanup = function()
			winsock.WSACleanup()
		end,
		socket = function()
			local descriptor = winsock.socket(1, 1, 0)
			if descriptor == invalid_socket then
				return nil, winsock.WSAGetLastError()
			end
			return descriptor
		end,
		connect = function(descriptor, path)
			if #path >= 108 then
				return false, "AF_UNIX path exceeds 107 bytes"
			end

			local endpoint = ffi.new("LilaWindowsSockaddrUn[1]")
			endpoint[0].sun_family = 1
			ffi.copy(endpoint[0].sun_path, path, #path)

			local result = winsock.connect(descriptor, endpoint, ffi.sizeof(endpoint[0]))
			if result == 0 then
				return true
			end
			return false, winsock.WSAGetLastError()
		end,
		so_error = function(descriptor)
			local value = ffi.new("int[1]")
			local length = ffi.new("int[1]", ffi.sizeof("int"))
			local result = winsock.getsockopt(descriptor, 0xffff, 0x1007, ffi.cast("char *", value), length)
			if result ~= 0 then
				return winsock.WSAGetLastError()
			end
			return value[0]
		end,
		send = function(descriptor, data, offset)
			local remaining = data:sub(offset)
			local count = winsock.send(descriptor, remaining, #remaining, 0)
			if count < 0 then
				return nil, winsock.WSAGetLastError()
			end
			return count
		end,
		recv = function(descriptor)
			local buffer = ffi.new("char[16384]")
			local count = winsock.recv(descriptor, buffer, 16384, 0)
			if count < 0 then
				return nil, winsock.WSAGetLastError()
			end
			return ffi.string(buffer, count)
		end,
		close = function(descriptor)
			winsock.closesocket(descriptor)
		end,
	}

	return cached_native_api
end

---Create a stream with the native WinSock API or test-provided operations.
---@param opts table|nil
---@return LilaWindowsUnixStream|nil stream
---@return string|nil error_message
function M.new(opts)
	opts = opts or {}

	local api, err = opts.api, nil
	if not api then
		api, err = native_api()
	end
	if not api then
		return nil, err
	end

	return setmetatable({
		api = api,
		uv = opts.uv or vim.uv,
		socket = nil,
		poll = nil,
		started = false,
		connecting = false,
		connected = false,
		closed = false,
		connect_callback = nil,
		read_callback = nil,
		writes = {},
	}, Stream)
end

---Watch only the readiness events needed by the current stream state.
---@return boolean|nil success
---@return string|nil error_message
function Stream:_watch()
	if not self.poll or self.closed then
		return nil, "Windows AF_UNIX stream is closed"
	end

	local events
	if self.connecting then
		events = "w"
	elseif self.read_callback and #self.writes > 0 then
		events = "rw"
	elseif self.read_callback then
		events = "r"
	elseif #self.writes > 0 then
		events = "w"
	end

	if not events then
		self.poll:stop()
		return true
	end

	local ok, err = self.poll:start(events, function(status, ready)
		self:_on_poll(status, ready)
	end)
	if ok == nil or ok == false then
		return nil, err
	end
	return true
end

---Finish a pending nonblocking connection.
function Stream:_finish_connect()
	local code = self.api.so_error(self.socket)
	local callback = self.connect_callback
	self.connect_callback = nil
	self.connecting = false

	if code ~= 0 then
		callback(socket_error(code))
		return
	end

	self.connected = true
	callback(nil)

	if not self.closed then
		self:_watch()
	end
end

---Receive all currently available bytes without blocking Neovim.
function Stream:_read()
	while self.read_callback and not self.closed do
		local data, err = self.api.recv(self.socket)

		if data == nil then
			if err ~= would_block then
				self.read_callback(socket_error(err), nil)
			end
			return
		end

		if data == "" then
			self.read_callback(nil, nil)
			return
		end

		self.read_callback(nil, data)
	end
end

---Advance queued writes, retaining any bytes not yet accepted by Winsock.
function Stream:_flush()
	while #self.writes > 0 and not self.closed do
		local item = self.writes[1]
		local count, err = self.api.send(self.socket, item.data, item.offset)

		if not count then
			if err ~= would_block then
				item.callback(socket_error(err))
			end
			break
		end

		if count == 0 then
			break
		end

		item.offset = item.offset + count
		if item.offset > #item.data then
			table.remove(self.writes, 1)
			item.callback(nil)
		end
	end

	if not self.closed then
		self:_watch()
	end
end

---Dispatch socket readiness from libuv.
---@param status number|string|nil
---@param ready string|nil
function Stream:_on_poll(status, ready)
	if self.closed then
		return
	end

	if status and status ~= 0 then
		local err = "Windows AF_UNIX poll failed: " .. tostring(status)
		if self.connect_callback then
			self.connect_callback(err)
		elseif self.read_callback then
			self.read_callback(err, nil)
		end
		return
	end

	if self.connecting then
		self:_finish_connect()
		return
	end

	ready = ready or ""
	if ready:find("r", 1, true) and self.read_callback then
		self:_read()
	end

	if not self.closed and ready:find("w", 1, true) and #self.writes > 0 then
		self:_flush()
	end
end

---Connect a Windows AF_UNIX socket to the selected file path.
---@param path string
---@param callback function Receives an error or nil
---@return boolean|nil success
---@return string|nil error_message
function Stream:connect(path, callback)
	if self.closed then
		return nil, "Windows AF_UNIX stream is closed"
	end

	local started, startup_err = self.api.startup()
	if not started then
		return nil, socket_error(startup_err)
	end
	self.started = true

	local descriptor, socket_err = self.api.socket()
	if not descriptor then
		return nil, socket_error(socket_err)
	end
	self.socket = descriptor

	local poll, poll_err = self.uv.new_socket_poll(tonumber(descriptor))
	if not poll then
		return nil, poll_err
	end
	self.poll = poll

	local connected, connect_err = self.api.connect(descriptor, path)
	if connected then
		self.connected = true
		callback(nil)
		return true
	end

	if connect_err ~= would_block and connect_err ~= in_progress and connect_err ~= already_connecting then
		return nil, socket_error(connect_err)
	end

	self.connecting = true
	self.connect_callback = callback
	return self:_watch()
end

---Start delivering available socket bytes.
---@param callback function Receives error and data
---@return boolean|nil success
---@return string|nil error_message
function Stream:read_start(callback)
	if not self.connected or self.closed then
		return nil, "Windows AF_UNIX stream is not connected"
	end

	self.read_callback = callback
	return self:_watch()
end

---Stop delivering socket bytes.
function Stream:read_stop()
	self.read_callback = nil
	if not self.closed then
		self:_watch()
	end
end

---Queue a complete write and report when all its bytes are accepted.
---@param data string
---@param callback function Receives an error or nil
---@return boolean|nil success
---@return string|nil error_message
function Stream:write(data, callback)
	if not self.connected or self.closed then
		return nil, "Windows AF_UNIX stream is not connected"
	end

	table.insert(self.writes, { data = data, offset = 1, callback = callback })
	self:_flush()
	return true
end

---Release the poll handle before closing its WinSock descriptor.
function Stream:close()
	if self.closed then
		return
	end

	self.closed = true
	self.connecting = false
	self.connected = false
	self.connect_callback = nil
	self.read_callback = nil
	self.writes = {}

	if self.poll then
		self.poll:stop()
		self.poll:close()
		self.poll = nil
	end

	if self.socket then
		self.api.close(self.socket)
		self.socket = nil
	end

	if self.started then
		self.api.cleanup()
		self.started = false
	end
end

---Report whether the adapter has released its resources.
---@return boolean
function Stream:is_closing()
	return self.closed
end

return M
