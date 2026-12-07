-- Run with LuaJIT from the repository root. Redis and the rasterizer are stubs.
package.path = "services/openresty-api/lua/?.lua;" .. package.path

local records = {}
local remaining, counted, deleted = 80, 0, 0
local answer
local png = "\137PNG\r\n\26\n"

package.preload["cjson.safe"] = function()
  return { encode = function(value) return value end, decode = function(value) return value end }
end

package.preload["lib.crypto"] = function()
  local index = 0
  return {
    random_id = function(prefix) return prefix .. "_123_abcd" end,
    random_index = function(size)
      index = index + 1
      return (index - 1) % size + 1
    end,
  }
end

package.preload["ngx.pipe"] = function()
  return { spawn = function()
    return {
      set_timeouts = function() end,
      write = function(_, svg) assert(svg:match("^<svg")); return #svg end,
      shutdown = function(_, direction) return direction == "stdin" end,
      stdout_read_all = function() return png end,
      wait = function() return true end,
    }
  end }
end

package.preload["lib.redis_client"] = function()
  return {
    get = function(key) return records[key] end,
    del = function(key)
      local present = records[key] and 1 or 0
      records[key] = nil
      deleted = deleted + present
      return present
    end,
    setex = function(key, ttl, value)
      records[key] = value
      if value.answer then answer = value.answer end
      return true
    end,
    call = function(command, script, count, key, limit)
      assert(command == "eval" and count == 1)
      local record = records[key]
      if not limit then
        records[key] = nil
        return record
      end
      assert(script:find("PTTL", 1, true) and script:find("PSETEX", 1, true))
      if not record or remaining <= 0 then return 0 end
      counted = counted + 1
      record.failedAttempts = record.failedAttempts + 1
      if record.failedAttempts >= limit then records[key] = nil end
      return 1
    end,
  }
end

ngx = { encode_base64 = function(value) assert(value == png); return "test-image" end }
local captcha = require "lib.captcha"
local challenge = assert(captcha.create("phone-hash", "ip-hash"))
assert(challenge.imageBase64 == "data:image/png;base64,test-image")

local result, err = captcha.verify(challenge.challengeId, {})
assert(not result and err == "CAPTCHA_CLICK_COUNT_INVALID")
local clicks = { { x = "10", y = 20 }, answer[2], answer[3], answer[4] }
result, err = captcha.verify(challenge.challengeId, clicks)
assert(not result and err == "CAPTCHA_COORDINATE_INVALID")
clicks[1] = { x = -1, y = 20 }
result, err = captcha.verify(challenge.challengeId, clicks)
assert(not result and err == "CAPTCHA_COORDINATE_INVALID")
for _ = 1, 2 do captcha.verify(challenge.challengeId, {}) end
result, err = captcha.verify(challenge.challengeId, answer)
assert(not result and err == "CAPTCHA_EXPIRED" and counted == 5)
assert(remaining == 80)

challenge = assert(captcha.create("phone-hash", "ip-hash"))
local verified = assert(captcha.verify(challenge.challengeId, answer))
assert(deleted == 1 and not captcha.verify(challenge.challengeId, answer))
assert(captcha.consume_token(verified.captchaToken).phoneHash == "phone-hash")
assert(not captcha.consume_token(verified.captchaToken))
print("CAPTCHA handler logic passed with stub Redis and PNG renderer")
