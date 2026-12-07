local cjson = require "cjson.safe"

local _M = {}

function _M.json_body()
  ngx.req.read_body()
  local body = ngx.req.get_body_data()
  if not body or body == "" then
    return {}
  end
  local decoded, err = cjson.decode(body)
  if not decoded then
    return nil, err
  end
  return decoded
end

local function is_trusted_proxy(ip)
  if not ip or ip == "" then
    return false
  end
  if ip == "127.0.0.1" or ip == "::1" then
    return true
  end
  local a, b = ip:match("^(%d+)%.(%d+)%.%d+%.%d+$")
  if not a then
    return false
  end
  local first, second = tonumber(a), tonumber(b)
  return first == 10 or (first == 172 and second >= 16 and second <= 31) or (first == 192 and second == 168)
end

function _M.client_ip()
  local remote = ngx.var.remote_addr or "0.0.0.0"
  if not is_trusted_proxy(remote) then
    return remote
  end
  local headers = ngx.req.get_headers()
  local real_ip = headers["x-real-ip"]
  if type(real_ip) == "string" and real_ip ~= "" then
    return real_ip:match("^%s*([^%s,]+)") or remote
  end
  local forwarded = headers["x-forwarded-for"]
  if type(forwarded) == "string" and forwarded ~= "" then
    local last = nil
    for item in forwarded:gmatch("[^,]+") do
      local trimmed = item:match("^%s*(.-)%s*$")
      if trimmed ~= "" then
        last = trimmed
      end
    end
    if last then
      return last
    end
  end
  return remote
end

function _M.bearer_token()
  local auth = ngx.req.get_headers()["authorization"] or ngx.req.get_headers()["Authorization"]
  if not auth or auth == "" then
    return nil
  end
  return auth:match("^[Bb]earer%s+(.+)$")
end

return _M
