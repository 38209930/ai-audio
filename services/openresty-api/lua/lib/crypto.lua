local cjson = require "cjson.safe"
local resty_string = require "resty.string"
local config = require "lib.config"

local openssl_hmac = require "resty.openssl.hmac"
local openssl_rand = require "resty.openssl.rand"

local _M = {}

local function to_hex(binary)
  return resty_string.to_hex(binary or "")
end

local function random_bytes(length)
  local raw = openssl_rand.bytes(length)
  if not raw or #raw ~= length then
    error("Secure random generator unavailable")
  end
  return raw
end

function _M.random_digits(length)
  local chars = {}
  for _ = 1, length do
    chars[#chars + 1] = tostring(_M.random_index(10) - 1)
  end
  return table.concat(chars)
end

function _M.random_index(size)
  local upper = 256 - (256 % size)
  local byte
  repeat
    byte = random_bytes(1):byte()
  until byte < upper
  return byte % size + 1
end

function _M.random_id(prefix)
  return string.format("%s_%d_%s", prefix, ngx.now() * 1000, to_hex(random_bytes(16)))
end

function _M.hmac_hex(value, secret)
  value = tostring(value or "")
  secret = secret or config.secrets.hmac

  local h = openssl_hmac.new(secret, "sha256")
  local updated = h and h:update(value)
  local digest = updated and h:final()
  if not digest then
    error("HMAC-SHA256 unavailable")
  end
  return to_hex(digest)
end

local function base64url(value)
  return ngx.encode_base64(value):gsub("+", "-"):gsub("/", "_"):gsub("=+$", "")
end

local function base64url_decode(value)
  value = tostring(value or ""):gsub("-", "+"):gsub("_", "/")
  local remainder = #value % 4
  if remainder > 0 then
    value = value .. string.rep("=", 4 - remainder)
  end
  return ngx.decode_base64(value)
end

function _M.jwt(payload, ttl_seconds)
  local header = { alg = "HS256", typ = "JWT" }
  payload = payload or {}
  payload.iat = ngx.time()
  payload.exp = payload.iat + ttl_seconds

  local signing_input = base64url(cjson.encode(header)) .. "." .. base64url(cjson.encode(payload))
  local signature = _M.hmac_hex(signing_input, config.secrets.jwt)
  return signing_input .. "." .. base64url(signature)
end

function _M.verify_jwt(token)
  local header_part, payload_part, signature_part = tostring(token or ""):match("^([^.]+)%.([^.]+)%.([^.]+)$")
  if not header_part or not payload_part or not signature_part then
    return nil, "TOKEN_MALFORMED"
  end

  local signing_input = header_part .. "." .. payload_part
  local expected = base64url(_M.hmac_hex(signing_input, config.secrets.jwt))
  if expected ~= signature_part then
    return nil, "TOKEN_SIGNATURE_INVALID"
  end

  local payload_json = base64url_decode(payload_part)
  local payload = cjson.decode(payload_json or "")
  if not payload then
    return nil, "TOKEN_PAYLOAD_INVALID"
  end
  if payload.exp and tonumber(payload.exp) and tonumber(payload.exp) < ngx.time() then
    return nil, "TOKEN_EXPIRED"
  end
  return payload
end

return _M
