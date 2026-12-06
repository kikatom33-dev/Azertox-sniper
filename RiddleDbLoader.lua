-- RiddleDbLoader.lua
-- Remote-first database loader with local cache, SHA-256 validation, fallback
-- entries, exact/variant/product lookup, and a last-resort Gemini call.
--
-- Expected placement:
--   RiddleDbLoader (ModuleScript)
--   RiddleNormalizer (ModuleScript)

local HttpService = game:GetService("HttpService")
local Normalizer
do
    -- ModuleScript path first; loadstring bootstrap path second.
    local loaded = false
    if script and script.Parent then
        local ok, value = pcall(function()
            return require(script.Parent.RiddleNormalizer)
        end)
        if ok and type(value) == "table" then
            Normalizer = value
            loaded = true
        end
    end

    if not loaded then
        local environment = (type(getgenv) == "function" and getgenv()) or _G
        Normalizer = environment.AzertoxRiddleNormalizer or environment.RiddleNormalizer
    end

    assert(type(Normalizer) == "table" and type(Normalizer.normalize) == "function", "RiddleNormalizer is not loaded")
end

local Loader = {}
Loader.__index = Loader

local request_ = http_request or request or (syn and syn.request) or (http and http.request)
local readfile_ = readfile
local writefile_ = writefile
local isfile_ = isfile

local FALLBACK_ENTRIES = {
    ["creator"] = {a = {"SAMMY"}, s = 3, t = {"sammy", "fallback"}},
    ["owner"] = {a = {"SAMMY"}, s = 3, t = {"sammy", "fallback"}},
    ["username"] = {a = {"SPYDERSAMMY"}, s = 3, t = {"sammy", "fallback"}},
    ["age"] = {a = {"24"}, s = 3, t = {"sammy", "fallback"}},
    ["favorite color"] = {a = {"BLUE"}, s = 3, t = {"sammy", "fallback"}},
    ["favorite food"] = {a = {"PIZZA"}, s = 3, t = {"sammy", "fallback"}},
    ["favorite sport"] = {a = {"FOOTBALL"}, s = 3, t = {"sammy", "fallback"}},
    ["favorite player"] = {a = {"RONALDO"}, s = 3, t = {"sammy", "fallback"}},
    ["favorite mutation"] = {a = {"YINYANG"}, s = 3, t = {"sammy", "fallback"}},
    ["favorite brainrot"] = {a = {"MEOWL"}, s = 3, t = {"sammy", "fallback"}},
    ["country"] = {a = {"USA"}, s = 3, t = {"sammy", "fallback"}},
    ["city"] = {a = {"SAOPAULO"}, s = 3, t = {"sammy", "fallback"}},
    ["birthplace"] = {a = {"ALGERIA"}, s = 3, t = {"sammy", "fallback"}},
    ["game name"] = {a = {"STEALABRAINROT"}, s = 3, t = {"sammy", "fallback"}},
    ["game release date"] = {a = {"MAY2025"}, s = 3, t = {"sammy", "fallback"}},
    ["max server size"] = {a = {"EIGHT"}, s = 3, t = {"sammy", "fallback"}},
    ["1 president united states"] = {a = {"George Washington"}, s = 3, t = {"history", "verified"}},
    ["black and white yin and yang"] = {a = {"balanced"}, s = 1, t = {"compound", "deduction"}},
    ["color grass"] = {a = {"green"}, s = 3, t = {"color", "verified"}},
    ["color sky"] = {a = {"blue"}, s = 3, t = {"color", "verified"}},
    ["sides does triangle have"] = {a = {"3"}, s = 3, t = {"math", "verified"}},
}

local function log(self, message)
    if type(self.options.logger) == "function" then
        pcall(self.options.logger, message, self)
    elseif type(print) == "function" then
        print("[RiddleDb] " .. tostring(message))
    end
end

local function cloneArray(values)
    local result = {}
    for index, value in ipairs(values or {}) do result[index] = value end
    return result
end

local function cloneEntry(entry)
    return {a = cloneArray(entry.a), s = entry.s, t = cloneArray(entry.t)}
end

local function jsonString(value)
    value = tostring(value or "")
    local bytes = {}
    for index = 1, #value do
        local byte = string.byte(value, index)
        if byte == 34 then
            bytes[#bytes + 1] = "\\\""
        elseif byte == 92 then
            bytes[#bytes + 1] = "\\\\"
        elseif byte == 8 then
            bytes[#bytes + 1] = "\\b"
        elseif byte == 12 then
            bytes[#bytes + 1] = "\\f"
        elseif byte == 10 then
            bytes[#bytes + 1] = "\\n"
        elseif byte == 13 then
            bytes[#bytes + 1] = "\\r"
        elseif byte == 9 then
            bytes[#bytes + 1] = "\\t"
        elseif byte < 32 then
            bytes[#bytes + 1] = string.format("\\u%04x", byte)
        else
            bytes[#bytes + 1] = string.char(byte)
        end
    end
    return '"' .. table.concat(bytes) .. '"'
end

local function jsonArray(values)
    local result = {}
    for _, value in ipairs(values or {}) do result[#result + 1] = jsonString(value) end
    return "[" .. table.concat(result, ",") .. "]"
end

local function canonicalEntries(entries)
    local keys = {}
    for key in pairs(entries or {}) do keys[#keys + 1] = tostring(key) end
    table.sort(keys)

    local result = {}
    for _, key in ipairs(keys) do
        local entry = entries[key]
        result[#result + 1] = jsonString(key) .. ":{" ..
            '"a":' .. jsonArray(entry.a) ..
            ',"s":' .. tostring(entry.s) ..
            ',"t":' .. jsonArray(entry.t) .. "}"
    end
    return "{" .. table.concat(result, ",") .. "}"
end

local bit = bit32 or bit
local MOD32 = 4294967296

local function add32(...)
    local result = 0
    for index = 1, select("#", ...) do
        result = (result + (select(index, ...) or 0)) % MOD32
    end
    return result
end

local function rotateRight(value, amount)
    if amount == 0 then return value end
    return bit.bor(bit.rshift(value, amount), bit.lshift(value, 32 - amount))
end

local SHA_K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b,
    0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01,
    0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7,
    0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152,
    0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
    0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819,
    0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08,
    0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f,
    0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function sha256Pure(message)
    assert(bit, "RiddleDbLoader requires bit32/bit or crypt.hash")

    local length = #message
    local bitLength = length * 8
    local high = math.floor(bitLength / MOD32)
    local low = bitLength % MOD32
    local data = message .. string.char(128)
    while (#data % 64) ~= 56 do data = data .. string.char(0) end

    local function appendWord(value)
        return string.char(
            math.floor(value / 16777216) % 256,
            math.floor(value / 65536) % 256,
            math.floor(value / 256) % 256,
            value % 256
        )
    end

    data = data .. appendWord(high) .. appendWord(low)

    local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

    for chunkStart = 1, #data, 64 do
        local w = {}
        for index = 1, 16 do
            local position = chunkStart + (index - 1) * 4
            local a, b, c, d = string.byte(data, position, position + 3)
            w[index] = bit.bor(bit.lshift(a, 24), bit.lshift(b, 16), bit.lshift(c, 8), d)
        end
        for index = 17, 64 do
            local x = w[index - 15]
            local y = w[index - 2]
            local s0 = bit.bxor(rotateRight(x, 7), rotateRight(x, 18), bit.rshift(x, 3))
            local s1 = bit.bxor(rotateRight(y, 17), rotateRight(y, 19), bit.rshift(y, 10))
            w[index] = add32(w[index - 16], s0, w[index - 7], s1)
        end

        local a, b, c, d = h0, h1, h2, h3
        local e, f, g, h = h4, h5, h6, h7
        for index = 1, 64 do
            local s1 = bit.bxor(rotateRight(e, 6), rotateRight(e, 11), rotateRight(e, 25))
            local choose = bit.bxor(bit.band(e, f), bit.band(bit.bnot(e), g))
            local temp1 = add32(h, s1, choose, SHA_K[index], w[index])
            local s0 = bit.bxor(rotateRight(a, 2), rotateRight(a, 13), rotateRight(a, 22))
            local majority = bit.bxor(bit.band(a, b), bit.band(a, c), bit.band(b, c))
            local temp2 = add32(s0, majority)

            h, g, f, e = g, f, e, add32(d, temp1)
            d, c, b, a = c, b, a, add32(temp1, temp2)
        end

        h0 = add32(h0, a); h1 = add32(h1, b); h2 = add32(h2, c); h3 = add32(h3, d)
        h4 = add32(h4, e); h5 = add32(h5, f); h6 = add32(h6, g); h7 = add32(h7, h)
    end

    return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end

local function sha256Hex(message)
    local hashers = {}
    if crypt and type(crypt.hash) == "function" then hashers[#hashers + 1] = crypt.hash end
    if syn and syn.crypt and type(syn.crypt.hash) == "function" then hashers[#hashers + 1] = syn.crypt.hash end

    for _, hasher in ipairs(hashers) do
        local ok, value = pcall(hasher, message, "sha256")
        if ok and type(value) == "string" and #value == 64 then return string.lower(value) end
        ok, value = pcall(hasher, message)
        if ok and type(value) == "string" and #value == 64 then return string.lower(value) end
    end
    return sha256Pure(message)
end

local function validEntry(entry)
    return type(entry) == "table"
        and type(entry.a) == "table"
        and #entry.a > 0
        and type(entry.s) == "number"
        and entry.s >= 1 and entry.s <= 3
        and type(entry.t) == "table"
end

function Loader.new(options)
    options = options or {}
    local self = setmetatable({
        options = options,
        cachePath = options.cachePath or "sab_riddle_db.json",
        entries = {},
        fallback = options.fallbackEntries or FALLBACK_ENTRIES,
        version = 0,
        source = "fallback",
        db = nil,
    }, Loader)

    self.primaryUrl = options.primaryUrl
    self.mirrorUrl = options.mirrorUrl
    if not self.primaryUrl and options.user and options.repo then
        self.primaryUrl = string.format("https://cdn.jsdelivr.net/gh/%s/%s@main/db.json", options.user, options.repo)
    end
    if not self.mirrorUrl and options.mirrorUser and options.mirrorRepo then
        self.mirrorUrl = string.format("https://cdn.jsdelivr.net/gh/%s/%s@main/db.json", options.mirrorUser, options.mirrorRepo)
    end

    return self
end

function Loader:_validateDb(db)
    if type(db) ~= "table" or type(db.entries) ~= "table" then return false, "shape" end
    if type(db.version) ~= "number" or db.version < 1 then return false, "version" end
    if type(db.count) ~= "number" then return false, "count" end
    local count = 0
    for key, entry in pairs(db.entries) do
        count = count + 1
        if type(key) ~= "string" or not validEntry(entry) then return false, "entry" end
    end
    if count ~= db.count then return false, "count mismatch" end
    local expected = sha256Hex(canonicalEntries(db.entries))
    if string.lower(tostring(db.checksum or "")) ~= expected then return false, "checksum" end
    return true
end

function Loader:_adopt(db, source, persist)
    self.db = db
    self.entries = db.entries
    self.version = db.version
    self.source = source

    if persist and type(writefile_) == "function" then
        local ok, encoded = pcall(function() return HttpService:JSONEncode(db) end)
        if ok then pcall(writefile_, self.cachePath, encoded) end
    end
end

function Loader:loadCache()
    if type(isfile_) ~= "function" or type(readfile_) ~= "function" then
        self.entries = self.fallback
        self.source = "fallback"
        return false, "file api unavailable"
    end
    local existsOk, exists = pcall(isfile_, self.cachePath)
    if not existsOk or not exists then
        self.entries = self.fallback
        self.source = "fallback"
        return false, "cache missing"
    end

    local ok, raw = pcall(readfile_, self.cachePath)
    if not ok then
        self.entries = self.fallback
        self.source = "fallback"
        return false, "cache read failed"
    end
    local decodedOk, db = pcall(function() return HttpService:JSONDecode(raw) end)
    if not decodedOk then
        self.entries = self.fallback
        self.source = "fallback"
        return false, "cache json invalid"
    end

    local valid, reason = self:_validateDb(db)
    if not valid then
        log(self, "cache rejeté: " .. tostring(reason))
        self.entries = self.fallback
        self.source = "fallback"
        return false, reason
    end

    self:_adopt(db, "cache", false)
    return true, db.version
end

function Loader:_requestUrl(url, body)
    if type(request_) ~= "function" or not url then return nil, "request unavailable" end
    local requestData = {
        Url = url,
        Method = body and "POST" or "GET",
        Headers = { ["Content-Type"] = "application/json", ["Cache-Control"] = "no-cache" },
        Body = body,
    }
    local ok, response = pcall(request_, requestData)
    if not ok or type(response) ~= "table" then return nil, "request failed" end
    local status = tonumber(response.StatusCode or response.Status or 0) or 0
    local responseBody = response.Body or response.body
    return status, responseBody
end

function Loader:_fetchDb(url)
    local status, body = self:_requestUrl(url)
    if not status or not body or status < 200 or status >= 300 then
        return nil, status, body
    end
    local ok, decoded = pcall(function() return HttpService:JSONDecode(body) end)
    if not ok then return nil, status, "json invalid" end
    local valid, reason = self:_validateDb(decoded)
    if not valid then return nil, status, reason end
    return decoded, status, nil
end

function Loader:reload()
    local urls = {}
    if self.primaryUrl then urls[#urls + 1] = self.primaryUrl end
    if self.mirrorUrl then urls[#urls + 1] = self.mirrorUrl end
    if #urls == 0 then return false, "no remote url" end

    for index, url in ipairs(urls) do
        local db, status, reason = self:_fetchDb(url)
        if db then
            if self.version > 0 and db.version <= self.version then
                log(self, "version " .. tostring(db.version) .. " conservée localement (courante " .. tostring(self.version) .. ")")
                return true, "unchanged"
            end
            self:_adopt(db, "remote", true)
            log(self, "version " .. tostring(db.version) .. " adoptée depuis " .. url)
            return true, "updated"
        end

        log(self, "échec " .. url .. " (" .. tostring(status or reason or "unknown") .. ")")
        if index == 1 and status ~= 404 and status ~= 429 and #urls > 1 then
            -- For non-404/429 errors the mirror is still attempted once: a
            -- transient CDN failure should not hide a healthy mirror.
        end
    end

    return false, "remote unavailable"
end

function Loader:boot()
    local cacheOk = self:loadCache()
    if self.options.loadRemoteOnBoot == false then
        return true, "cache only"
    end
    -- A valid cache is already fast and verified. Do not spend a network
    -- round-trip during every game launch; the GUI can call reload() manually.
    if cacheOk and self.options.refreshWhenCached ~= true then
        return true, "cache only"
    end
    return self:reload()
end

function Loader:_find(key)
    if self.entries and self.entries[key] then
        return self.entries[key], self.source, key
    end
    if self.fallback and self.fallback[key] then
        return self.fallback[key], "fallback", key
    end
    return nil
end

function Loader:_direct(question)
    for _, key in ipairs(Normalizer.variants(question)) do
        local entry, source, matchedKey = self:_find(key)
        if entry then return cloneEntry(entry), source, matchedKey end
    end
    return nil
end

local function cartesian(lists, limit)
    local combinations = {{}}
    for _, answers in ipairs(lists) do
        local nextCombinations = {}
        for _, prefix in ipairs(combinations) do
            for _, answer in ipairs(answers) do
                local combination = cloneArray(prefix)
                combination[#combination + 1] = answer
                nextCombinations[#nextCombinations + 1] = combination
                if #nextCombinations >= limit then break end
            end
            if #nextCombinations >= limit then break end
        end
        combinations = nextCombinations
        if #combinations == 0 then break end
    end

    local result, seen = {}, {}
    for _, combination in ipairs(combinations) do
        local answer = table.concat(combination, "")
        if not seen[answer] then
            seen[answer] = true
            result[#result + 1] = answer
        end
    end
    return result
end

function Loader:_askGemini(question)
    local key = self.options.geminiApiKey
    if not key then return nil end

    local endpoint = self.options.geminiEndpoint or
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent"
    local encodedKey = key
    pcall(function() encodedKey = HttpService:UrlEncode(key) end)

    local payload = {
        contents = {{role = "user", parts = {{text =
            "Return exactly one answer token for this Roblox riddle. " ..
            "Use one word only, with no spaces, punctuation, explanation, or quotes.\n" .. question
        }}}},
        generationConfig = {
            maxOutputTokens = 64,
            thinkingConfig = {thinkingLevel = "MINIMAL"},
        },
    }
    local encoded = HttpService:JSONEncode(payload)
    local status, body = self:_requestUrl(endpoint .. "?key=" .. encodedKey, encoded)
    if not status or status < 200 or status >= 300 or not body then return nil end

    local ok, decoded = pcall(function() return HttpService:JSONDecode(body) end)
    if not ok then return nil end
    local text = decoded.candidates
        and decoded.candidates[1]
        and decoded.candidates[1].content
        and decoded.candidates[1].content.parts
        and decoded.candidates[1].content.parts[1]
        and decoded.candidates[1].content.parts[1].text
    text = tostring(text or ""):gsub("^[`\"']+", ""):gsub("[`\"']+$", ""):match("^%s*(.-)%s*$") or ""
    if text == "" or text:find("%s") or not text:match("^[%w_%-]+$") then return nil end
    return text
end

function Loader:_missing(question)
    if type(self.options.onMissing) == "function" then
        pcall(self.options.onMissing, question, self)
    else
        log(self, "question manquante: " .. tostring(question))
    end
end

function Loader:lookup(question)
    question = tostring(question or "")
    if question == "" then return {answers = {}, source = "none", question = question} end

    local direct, source, key = self:_direct(question)
    if direct then
        return {answers = cloneArray(direct.a), source = source, key = key, score = direct.s, tags = cloneArray(direct.t)}
    end

    local parts = Normalizer.parts(question)
    if #parts > 1 then
        local lists, score, tags = {}, 3, {}
        local valid = true
        for _, part in ipairs(parts) do
            local entry = self:_direct(part)
            if not entry then valid = false break end
            lists[#lists + 1] = entry.a
            score = math.min(score, entry.s or 1)
            for _, tag in ipairs(entry.t or {}) do tags[#tags + 1] = tag end
        end
        if valid then
            return {answers = cartesian(lists, 12), source = "product", score = score, tags = tags}
        end
    end

    local aiAnswer = self:_askGemini(question)
    if not aiAnswer and type(self.options.aiResolver) == "function" then
        local ok, value = pcall(self.options.aiResolver, question, self)
        if ok then aiAnswer = value end
    end
    if type(aiAnswer) == "string" and aiAnswer ~= "" then
        return {answers = {aiAnswer}, source = "ai", score = 1, tags = {"ai"}}
    end

    self:_missing(question)
    return {answers = {}, source = "none", question = question}
end

function Loader:resolve(question)
    local result = self:lookup(question)
    return result.answers[1], result
end

function Loader:getStatus()
    return {version = self.version, source = self.source, cachePath = self.cachePath, primaryUrl = self.primaryUrl, mirrorUrl = self.mirrorUrl}
end

Loader.FALLBACK_ENTRIES = FALLBACK_ENTRIES
Loader.canonicalEntries = canonicalEntries
Loader.sha256Hex = sha256Hex

return Loader
