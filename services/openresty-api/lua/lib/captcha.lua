local cjson = require "cjson.safe"
local crypto = require "lib.crypto"
local redis = require "lib.redis_client"
local pipe = require "ngx.pipe"

local _M = {}

local CHARS = {"学", "习", "工", "具", "视", "频", "字", "幕", "音", "画", "方", "案", "模", "型", "程", "序"}
local WIDTH = 360
local HEIGHT = 160
local TTL = 120
local TOKEN_TTL = 300
local TOLERANCE = 26
local MAX_ATTEMPTS = 5

local COUNT_FAILURE = [[
  local raw = redis.call("GET", KEYS[1])
  if not raw then return 0 end
  local remaining = redis.call("PTTL", KEYS[1])
  if remaining <= 0 then return 0 end
  local record = cjson.decode(raw)
  record.failedAttempts = (record.failedAttempts or 0) + 1
  if record.failedAttempts >= tonumber(ARGV[1]) then
    redis.call("DEL", KEYS[1])
  else
    redis.call("PSETEX", KEYS[1], remaining, cjson.encode(record))
  end
  return 1
]]

local CONSUME_TOKEN = [[
  local raw = redis.call("GET", KEYS[1])
  if raw then redis.call("DEL", KEYS[1]) end
  return raw
]]

local function sample_chars(count)
  local picked = {}
  local used = {}
  while #picked < count do
    local index = crypto.random_index(#CHARS)
    if not used[index] then
      used[index] = true
      picked[#picked + 1] = CHARS[index]
    end
  end
  return picked
end

local function positions_for(chars)
  local points = {}
  local slots = {}
  for index = 1, #chars do
    slots[index] = index
  end
  for index, char in ipairs(chars) do
    local slot = table.remove(slots, crypto.random_index(#slots))
    local x = 56 + (slot - 1) * 82 + math.random(-10, 10)
    local y = 62 + math.random(-24, 34)
    points[#points + 1] = { char = char, x = x, y = y }
  end
  return points
end

local function svg(points)
  local parts = {
    string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">', WIDTH, HEIGHT, WIDTH, HEIGHT),
    '<rect width="100%" height="100%" fill="#f8fafc"/>',
    '<path d="M0 35 C80 10 130 80 210 40 S310 20 360 58" fill="none" stroke="#cbd5e1" stroke-width="2"/>',
    '<path d="M0 118 C75 150 145 96 225 128 S315 145 360 112" fill="none" stroke="#d1d5db" stroke-width="2"/>',
  }
  for i = 1, 18 do
    parts[#parts + 1] = string.format('<circle cx="%d" cy="%d" r="%d" fill="#e2e8f0" opacity="0.75"/>', math.random(8, WIDTH - 8), math.random(8, HEIGHT - 8), math.random(1, 3))
  end
  for _, point in ipairs(points) do
    local rotate = math.random(-18, 18)
    parts[#parts + 1] = string.format(
      '<text x="%d" y="%d" text-anchor="middle" dominant-baseline="middle" font-family="Noto Sans CJK SC, sans-serif" font-size="38" font-weight="700" fill="#111827" transform="rotate(%d %d %d)">%s</text>',
      point.x, point.y, rotate, point.x, point.y, point.char
    )
  end
  parts[#parts + 1] = "</svg>"
  return table.concat(parts)
end

local function render_png(points)
  local process, err = pipe.spawn({ "/usr/bin/rsvg-convert", "--format=png" })
  if not process then
    return nil, err
  end
  process:set_timeouts(1000, 1000, 1000, 1000)
  local written, write_err = process:write(svg(points))
  local closed, close_err = process:shutdown("stdin")
  if not written or not closed then
    return nil, write_err or close_err
  end
  local png, read_err = process:stdout_read_all()
  local ok = process:wait()
  if not ok or not png or png:sub(1, 8) ~= "\137PNG\r\n\26\n" then
    return nil, read_err or "Captcha image generation failed"
  end
  return png
end

function _M.create(phone_hash, ip_hash)
  local chars = sample_chars(4)
  local points = positions_for(chars)
  local png, image_err = render_png(points)
  if not png then
    return nil, image_err
  end
  local challenge_id = crypto.random_id("cap")
  local prompt = "请按顺序点击：" .. table.concat(chars, " ")
  local record = {
    phoneHash = phone_hash,
    ipHash = ip_hash,
    prompt = prompt,
    answer = points,
    failedAttempts = 0,
    used = false,
  }

  local ok, err = redis.setex("ai_audio:captcha:challenge:" .. challenge_id, TTL, cjson.encode(record))
  if not ok then
    return nil, err
  end

  return {
    challengeId = challenge_id,
    imageBase64 = "data:image/png;base64," .. ngx.encode_base64(png),
    prompt = prompt,
    expiresIn = TTL,
  }
end

local function in_bounds(value, upper)
  return type(value) == "number" and value >= 0 and value < upper
end

local function matches(click, answer)
  if type(click) ~= "table" or not in_bounds(click.x, WIDTH) or not in_bounds(click.y, HEIGHT) then
    return false
  end
  local dx, dy = click.x - answer.x, click.y - answer.y
  return dx * dx + dy * dy <= TOLERANCE * TOLERANCE
end

local function verification_failed(key, code)
  local counted = redis.call("eval", COUNT_FAILURE, 1, key, MAX_ATTEMPTS)
  if not counted then
    return nil, "CAPTCHA_UNAVAILABLE"
  end
  if counted == 0 then
    return nil, "CAPTCHA_EXPIRED"
  end
  return nil, code
end

function _M.verify(challenge_id, clicks)
  if type(challenge_id) ~= "string" or not challenge_id:match("^cap_%d+_%x+$") or #challenge_id > 80 then
    return nil, "CAPTCHA_EXPIRED"
  end
  local key = "ai_audio:captcha:challenge:" .. challenge_id
  local raw, err = redis.get(key)
  if not raw then
    return nil, err and "CAPTCHA_UNAVAILABLE" or "CAPTCHA_EXPIRED"
  end

  local record = cjson.decode(raw)
  if not record or record.used then
    return nil, "CAPTCHA_USED"
  end
  if type(clicks) ~= "table" or #clicks ~= #record.answer then
    return verification_failed(key, "CAPTCHA_CLICK_COUNT_INVALID")
  end

  for index, answer in ipairs(record.answer) do
    if not matches(clicks[index], answer) then
      return verification_failed(key, "CAPTCHA_COORDINATE_INVALID")
    end
  end

  local token = crypto.random_id("ct")
  local deleted = redis.del(key)
  if not deleted then
    return nil, "CAPTCHA_UNAVAILABLE"
  end
  if deleted ~= 1 then
    return nil, "CAPTCHA_EXPIRED"
  end
  local token_record = {
    phoneHash = record.phoneHash,
    ipHash = record.ipHash,
    challengeId = challenge_id,
  }
  local ok = redis.setex("ai_audio:captcha:token:" .. token, TOKEN_TTL, cjson.encode(token_record))
  if not ok then
    return nil, "CAPTCHA_UNAVAILABLE"
  end

  return {
    captchaToken = token,
    expiresIn = TOKEN_TTL,
  }
end

function _M.consume_token(token)
  if type(token) ~= "string" or #token > 80 or not token:match("^ct_%d+_%x+$") then
    return nil, "CAPTCHA_TOKEN_EXPIRED"
  end
  local key = "ai_audio:captcha:token:" .. token
  local raw, err = redis.call("eval", CONSUME_TOKEN, 1, key)
  if not raw or raw == ngx.null then
    if err then
      return nil, "CAPTCHA_UNAVAILABLE"
    end
    return nil, "CAPTCHA_TOKEN_EXPIRED"
  end
  return cjson.decode(raw)
end

return _M
