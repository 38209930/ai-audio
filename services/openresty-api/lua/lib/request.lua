local cjson = require "cjson.safe"
local ffi = require "ffi"

ffi.cdef[[
  int inet_pton(int af, const char *src, void *dst);
  const char *inet_ntop(int af, const void *src, char *dst, unsigned int size);
]]

local function normalized_ip(value)
  if type(value) ~= "string" or #value > 45 or value:find("[^%x.:]") then
    return nil
  end
  local family = value:find(":", 1, true) and 10 or 2
  local address = ffi.new("unsigned char[16]")
  local output = ffi.new("char[46]")
  if ffi.C.inet_pton(family, value, address) == 1 and ffi.C.inet_ntop(family, address, output, 46) ~= nil then
    return ffi.string(output)
  end
end

local trusted_proxies = {}
for configured in (os.getenv("TRUSTED_PROXY_IPS") or ""):gmatch("[^,%s]+") do
  local address = normalized_ip(configured)
  if not address then
    error("Invalid IP address in TRUSTED_PROXY_IPS")
  end
  trusted_proxies[address] = true
end

local _M = {}

function _M.json_body()
  ngx.req.read_body()
  local body = ngx.req.get_body_data()
  if not body or body == "" then
    return {}
  end
  local decoded, err = cjson.decode(body)
  if type(decoded) ~= "table" then
    return nil, err or "JSON object required"
  end
  return decoded
end

function _M.client_ip()
  local remote = ngx.var.remote_addr or "0.0.0.0"
  if not trusted_proxies[normalized_ip(remote)] then
    return remote
  end
  return normalized_ip(ngx.req.get_headers()["x-real-ip"]) or remote
end

function _M.bearer_token()
  local auth = ngx.req.get_headers()["authorization"] or ngx.req.get_headers()["Authorization"]
  if type(auth) ~= "string" then
    return nil
  end
  return auth:match("^[Bb]earer%s+(.+)$")
end

return _M
