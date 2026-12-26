-- Small bounded in-memory request rate limiter.
local RateLimiter = {}
RateLimiter.__index = RateLimiter

function RateLimiter.new(options)
    options = options or {}
    local self = setmetatable({}, RateLimiter)
    self.clock = options.clock or function() return os.epoch("utc") end
    self.windowMs = options.windowMs or 10000
    self.maxPerWindow = options.maxPerWindow or 20
    self.maxBuckets = options.maxBuckets or 1024
    self.buckets = {}
    self.count = 0
    assert(self.windowMs >= 1000 and self.windowMs <= 60000, "invalid rate window")
    assert(self.maxPerWindow >= 1 and self.maxPerWindow <= 1000, "invalid rate limit")
    assert(self.maxBuckets >= 16 and self.maxBuckets <= 8192, "invalid bucket limit")
    return self
end

function RateLimiter:allow(principal, permission)
    if type(principal) ~= "table" or type(principal.user_id) ~= "string"
        or #principal.user_id < 1 or #principal.user_id > 48
        or not principal.user_id:match("^[%w_%-]+$")
        or type(principal.device_id) ~= "string" or #principal.device_id < 1
        or #principal.device_id > 64 or not principal.device_id:match("^[%w_%-]+$")
        or type(permission) ~= "string" or #permission < 1 or #permission > 64
        or not permission:match("^[%w_.%-]+$") then
        return false, "invalid rate limit identity"
    end
    local key = principal.user_id .. "|" .. principal.device_id .. "|" .. permission
    local now = self.clock()
    local bucket = self.buckets[key]
    if not bucket then
        if self.count >= self.maxBuckets then
            local oldestKey, oldestTime
            for candidate, item in pairs(self.buckets) do
                if not oldestTime or item.started_at < oldestTime then
                    oldestKey, oldestTime = candidate, item.started_at
                end
            end
            if oldestKey and now - oldestTime >= self.windowMs then
                self.buckets[oldestKey] = nil
                self.count = math.max(0, self.count - 1)
            else
                return false, "rate limiter capacity reached"
            end
        end
        bucket = { started_at = now, count = 0 }
        self.buckets[key] = bucket
        self.count = self.count + 1
    elseif now - bucket.started_at >= self.windowMs then
        bucket.started_at = now
        bucket.count = 0
    end
    bucket.count = bucket.count + 1
    if bucket.count > self.maxPerWindow then return false, "request rate limit exceeded" end
    return true
end

return RateLimiter
