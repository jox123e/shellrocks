local socket = {
    _VERSION = "LuaSocket 3.0.0",
    _DATAGRAMSIZE = 8192,
    _DEBUG = false,
    url = require("socket.url"),
    dns = {}
}

local base_time = os.time()
local base_clock = os.clock()
local tmp_counter = 0

local function exec_capture(cmd)
    tmp_counter = tmp_counter + 1
    local dir = (os.getenv("TMPDIR") or "."):gsub("/$", "")
    local tmp = string.format("%s/.lua_sock_%d_%d_%d.tmp", dir, os.time(), math.random(10000, 99999), tmp_counter)
    local ok = os.execute(string.format("%s > '%s' 2>/dev/null", cmd, tmp))
    local f = io.open(tmp, "r")
    local out = f and f:read("*a") or ""
    if f then f:close() end
    os.remove(tmp)
    return (out:gsub("[\r\n]+$", "")), ok
end

function socket.gettime() return base_time + (os.clock() - base_clock) end
function socket.sleep(sec)
    sec = tonumber(sec) or 0
    if sec > 0 then os.execute("sleep " .. tostring(sec)) end
end

function socket.protect(func)
    return function(...)
        local ok, r1, r2, r3, r4 = pcall(func, ...)
        if not ok then return nil, r1 end
        return r1, r2, r3, r4
    end
end

function socket.newtry(finalizer)
    return function(ret, err)
        if not ret then
            if finalizer then pcall(finalizer) end
            error(err or "socket error", 2)
        end
        return ret
    end
end

socket.try = socket.newtry()
function socket.skip(d, ...) return select(d + 1, ...) end

function socket.choose(choices)
    return function(name, opt1, opt2)
        if type(name) ~= "string" then name, opt1, opt2 = "default", name, opt1 end
        local f = choices[name or "nil"]
        if not f then error("unknown key (" .. tostring(name) .. ")", 3) end
        return f(opt1, opt2)
    end
end

local sinkt, sourcet = {}, {}

sinkt.default = function(sock)
    return function(chunk)
        if not chunk then sock:close(); return 1 end
        return sock:send(chunk)
    end
end
sinkt["close-when-done"] = sinkt.default
sinkt["keep-open"] = function(sock)
    return function(chunk)
        if chunk then return sock:send(chunk) end
        return 1
    end
end

sourcet.default = function(sock)
    return function()
        local chunk, err = sock:receive(socket._DATAGRAMSIZE)
        if chunk then return chunk
        elseif err == "closed" then return nil
        else return nil, err end
    end
end
sourcet["by-length"] = function(sock, length)
    return function()
        if length <= 0 then return nil end
        local chunk, err = sock:receive(math.min(socket._DATAGRAMSIZE, length))
        if err then return nil, err end
        length = length - #chunk
        return chunk
    end
end
sourcet["until-closed"] = sourcet.default

socket.sink = socket.choose(sinkt)
socket.source = socket.choose(sourcet)

function socket.dns.gethostname()
    local name = exec_capture("hostname")
    return (name ~= "" and name) or "localhost"
end

function socket.dns.toip(address)
    address = tostring(address or ""):lower()
    if address == "localhost" or address == "127.0.0.1" or address == "*" then
        return "127.0.0.1", { name = "localhost", alias = { "127.0.0.1" }, ip = { "127.0.0.1" } }
    end
    if address == "::1" or address == "ip6-localhost" then
        return "::1", { name = "localhost", alias = {}, ip = { "::1" } }
    end
    if address:match("^%d+%.%d+%.%d+%.%d+$") then
        return address, { name = address, alias = {}, ip = { address } }
    end
    local safe = address:gsub("[^%w%.%-]", "")
    local out = exec_capture("nslookup " .. safe)
    local ips = {}
    for ip in out:gmatch("Address:%s*(%d+%.%d+%.%d+%.%d+)") do table.insert(ips, ip) end
    local target = ips[#ips]
    if target then return target, { name = safe, alias = {}, ip = ips } end
    return nil, "host not found"
end

function socket.dns.tohostname(address)
    address = tostring(address or ""):lower()
    if address == "127.0.0.1" or address == "::1" or address == "localhost" then
        return "localhost", { name = "localhost", alias = {}, ip = { address } }
    end
    local safe = address:gsub("[^%w%.%-:]", "")
    local out = exec_capture("nslookup " .. safe)
    local name = out:match("name%s*=%s*([^%s\r\n]+)")
    if name then
        name = name:gsub("%.$", "")
        return name, { name = name, alias = {}, ip = { safe } }
    end
    return nil, "host not found"
end

function socket.dns.getaddrinfo(address, service)
    local ip, info = socket.dns.toip(address or "localhost")
    if not ip then return nil, info end
    local res = {}
    for _, item in ipairs(info.ip) do
        table.insert(res, { family = item:find(":") and "inet6" or "inet", addr = item, port = tonumber(service) or 0 })
    end
    return res
end

function socket.dns.getnameinfo(address, port)
    local host, err = socket.dns.tohostname(address)
    if not host then return nil, err end
    return host, tostring(port or 0)
end

local TCP = {}
TCP.__index = TCP

function TCP:settimeout(v, m) self._timeout = v; self._timeout_mode = m or "b"; return 1 end
function TCP:gettimeout() return self._timeout end
function TCP:setoption(o, v) self._options[o] = v; return 1 end
function TCP:getoption(o) return self._options[o] end
function TCP:setstats(r, s, a) self._stats = { received = r or 0, sent = s or 0, age = a or socket.gettime() }; return 1 end
function TCP:getstats() return self._stats.received, self._stats.sent, socket.gettime() - self._stats.age end
function TCP:getfd() return self._fd end
function TCP:setfd(fd) self._fd = fd; return 1 end
function TCP:dirty() return #self._recv_buf > 0 end
function TCP:getsockname() return self._local_addr or "127.0.0.1", self._local_port or 0, self._family end

function TCP:getpeername()
    if not self._peer_addr then return nil, "not connected" end
    return self._peer_addr, self._peer_port, self._family
end

function TCP:bind(address, port)
    if address == "*" or address == "localhost" or not address then address = "127.0.0.1" end
    self._local_addr = address
    self._local_port = tonumber(port) or 0
    self._state = "bound"
    return 1
end

function TCP:listen(backlog)
    if self._state ~= "bound" then return nil, "socket not bound" end
    self._backlog = backlog or 32
    self._state = "server"
    return 1
end

function TCP:accept()
    if self._state ~= "server" then return nil, "calling 'accept' on non-server socket" end
    if self._timeout and self._timeout >= 0 then
        socket.sleep(math.min(self._timeout, 0.1))
        return nil, "timeout"
    end
    return nil, "server sockets restricted by iOS sandbox"
end

function TCP:connect(address, port)
    port = tonumber(port)
    if not address or not port then return nil, "invalid address or port" end
    if address == "localhost" then address = "127.0.0.1" end
    local safe = tostring(address):gsub("[^%w%.%-:]", "")
    local proto = (port == 443) and "https" or "http"
    local _, ok = exec_capture(string.format("curl -s -I --connect-timeout %d '%s://%s:%d'", self._timeout or 10, proto, safe, port))
    if not ok then return nil, "connection refused or timeout" end
    self._peer_addr = safe
    self._peer_port = port
    self._state = "client"
    return 1
end

function TCP:send(data, i, j)
    if self._state ~= "client" then return nil, "closed" end
    data = tostring(data):sub(i or 1, j or -1)
    self._stats.sent = self._stats.sent + #data
    table.insert(self._send_buf, data)
    return #data
end

function TCP:receive(pattern, prefix)
    if self._state ~= "client" then return nil, "closed" end
    prefix = prefix or ""
    if #self._recv_buf == 0 then return nil, "closed", prefix end
    local chunk = table.remove(self._recv_buf, 1)
    self._stats.received = self._stats.received + #chunk
    return prefix .. chunk
end

function TCP:shutdown(m) self._shutdown = m or "both"; return 1 end
function TCP:close() self._state = "closed"; self._recv_buf = {}; self._send_buf = {}; return 1 end

local function crear_tcp(family)
    return setmetatable({
        _family = family or "inet", _state = "master", _fd = math.random(3, 1024),
        _timeout = nil, _options = {}, _recv_buf = {}, _send_buf = {},
        _stats = { received = 0, sent = 0, age = socket.gettime() }
    }, TCP)
end

function socket.tcp()  return crear_tcp("unspec") end
function socket.tcp4() return crear_tcp("inet") end
function socket.tcp6() return crear_tcp("inet6") end

function socket.connect(address, port, locaddr, locport, family)
    local sock = crear_tcp(family)
    if locaddr or locport then
        local ok, err = sock:bind(locaddr, locport)
        if not ok then return nil, err end
    end
    local ok, err = sock:connect(address, port)
    if not ok then return nil, err end
    return sock
end

function socket.connect4(a, p, la, lp) return socket.connect(a, p, la, lp, "inet") end
function socket.connect6(a, p, la, lp) return socket.connect(a, p, la, lp, "inet6") end

function socket.bind(address, port, backlog)
    local sock = socket.tcp()
    sock:setoption("reuseaddr", true)
    local ok, err = sock:bind(address, port)
    if not ok then return nil, err end
    ok, err = sock:listen(backlog)
    if not ok then return nil, err end
    return sock
end

local UDP = {}
UDP.__index = UDP

function UDP:settimeout(v) self._timeout = v; return 1 end
function UDP:gettimeout() return self._timeout end
function UDP:setoption(o, v) self._options[o] = v; return 1 end
function UDP:getoption(o) return self._options[o] end
function UDP:getsockname() return self._local_addr or "127.0.0.1", self._local_port or 0, self._family end

function UDP:getpeername()
    if not self._peer_addr then return nil, "not connected" end
    return self._peer_addr, self._peer_port, self._family
end

function UDP:setsockname(addr, port)
    if addr == "*" or addr == "localhost" or not addr then addr = "127.0.0.1" end
    self._local_addr = addr
    self._local_port = tonumber(port) or 0
    return 1
end

function UDP:setpeername(addr, port)
    if addr == "*" then self.peer_addr, self.peer_port = nil, nil; return 1 end
    if addr == "localhost" then addr = "127.0.0.1" end
    self.peer_addr = addr
    self.peer_port = tonumber(port)
    return 1
end

function UDP:send(data)
    if not self.peer_addr then return nil, "unbound peer" end
    return 1
end

function UDP:sendto(data, ip, port)
    if not ip or not port then return nil, "invalid destination" end
    return 1
end

function UDP:receive(size)
    if self.timeout and self.timeout >= 0 then socket.sleep(math.min(self.timeout, 0.05)) end
    return nil, "timeout"
end

function UDP:receivefrom(size)
    return self:receive(size)
end

function UDP:close()
    self.closed = true
    return 1
end

local function crear_udp(family)
    return setmetatable({ family = family or "inet", options = {}, timeout = nil }, UDP)
end

function socket.udp()  return crear_udp("unspec") end
function socket.udp4() return crear_udp("inet") end
function socket.udp6() return crear_udp("inet6") end

function socket.select(recvt, sendt, timeout)
    recvt, sendt = recvt or {}, sendt or {}
    local ready_r, ready_s = {}, {}
    for _, s in ipairs(recvt) do
        if type(s) == "table" and s.dirty and s:dirty() then
            table.insert(ready_r, s); ready_r[s] = true
        end
    end
    for _, s in ipairs(sendt) do
        if type(s) == "table" and s._state == "client" then
            table.insert(ready_s, s); ready_s[s] = true
        end
    end
    if #ready_r == 0 and #ready_s == 0 then
        if timeout and timeout > 0 then socket.sleep(timeout) end
        return ready_r, ready_s, "timeout"
    end
    return ready_r, ready_s
end

return socket