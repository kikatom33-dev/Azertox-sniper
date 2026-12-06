-- RiddleNormalizer.lua
-- Keep this pipeline byte-for-byte compatible with build.js:
-- lowercase -> aliases -> connector removal -> ordinal digits -> protected
-- phrases -> separator parts -> order hint -> multipliers -> numeric suffix.

local Normalizer = {}

local ORDINAL_TO_DIGIT = {
    first = "1", second = "2", third = "3", fourth = "4", fifth = "5",
    sixth = "6", seventh = "7", eighth = "8", ninth = "9", tenth = "10",
    eleventh = "11", twelfth = "12", thirteenth = "13",
}

local DIGIT_TO_ORDINAL = {
    ["1"] = "first", ["2"] = "second", ["3"] = "third", ["4"] = "fourth",
    ["5"] = "fifth", ["6"] = "sixth", ["7"] = "seventh", ["8"] = "eighth",
    ["9"] = "ninth", ["10"] = "tenth", ["11"] = "eleventh", ["12"] = "twelfth",
    ["13"] = "thirteenth",
}

local NUMERIC_WORDS = {
    fourteen = 14, fifteen = 15, sixteen = 16, seventeen = 17,
    eighteen = 18, nineteen = 19, twenty = 20, thirty = 30,
    forty = 40, fifty = 50, sixty = 60, seventy = 70,
    eighty = 80, ninety = 90,
}

local PROTECTED_PHRASES = {"black and white", "yin and yang"}

local function wordReplace(text, word, replacement)
    return text:gsub("%f[%w]" .. word .. "%f[^%w]", replacement)
end

local function removeWords(text, words)
    for _, word in ipairs(words) do
        text = wordReplace(text, word, " ")
    end
    return text
end

local function ordinalDigits(text)
    text = text:gsub("%f[%w](%d+)[stndrht]+%f[^%w]", "%1")
    for word, digit in pairs(ORDINAL_TO_DIGIT) do
        text = wordReplace(text, word, digit)
    end
    return text
end

local function numericValue(token)
    local digit = tonumber(token)
    if digit then return digit end
    return NUMERIC_WORDS[token]
end

local function expandMultiplier(part)
    local count
    local base = part

    if part:find("%f[%w]twice%f[^%w]") then
        count = 2
        base = part:gsub("%f[%w]twice%f[^%w]", " ")
    elseif part:find("%f[%w]thrice%f[^%w]") then
        count = 3
        base = part:gsub("%f[%w]thrice%f[^%w]", " ")
    else
        local n = part:match("%f[%w](%d)[%s]+times%f[^%w]")
        if not n then n = part:match("%f[%w](10)[%s]+times%f[^%w]") end
        if n then
            count = tonumber(n)
            base = part:gsub("%f[%w]" .. n .. "%s+times%f[^%w]", " ")
        end
    end

    base = base:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    if not count or count < 2 or count > 10 or base == "" then return {part} end

    local result = {}
    for _ = 1, count do result[#result + 1] = base end
    return result
end

local function splitSegment(segment)
    segment = segment:gsub("%f[%w]followed%s+by%f[^%w]", "|")
    segment = segment:gsub("%f[%w]then%f[^%w]", "|")
    segment = segment:gsub("%f[%w]plus%f[^%w]", "|")
    segment = segment:gsub("%f[%w]and%f[^%w]", "|")
    segment = segment:gsub("[,&]", "|")

    local result = {}
    for part in segment:gmatch("[^|]+") do
        part = part:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
        if part ~= "" then
            for _, expanded in ipairs(expandMultiplier(part)) do
                result[#result + 1] = expanded
            end
        end
    end
    return result
end

local function splitParts(text)
    local before, order, after = text:match("^(.-)%f[%w]at%s+the%s+(end)%f[^%w](.*)$")
    if not before then
        before, order, after = text:match("^(.-)%f[%w]at%s+the%s+(start)%f[^%w](.*)$")
    end

    local parts
    if before then
        local left = splitSegment(before)
        local right = splitSegment(after)
        parts = {}
        if order == "start" then
            for _, part in ipairs(right) do parts[#parts + 1] = part end
            for _, part in ipairs(left) do parts[#parts + 1] = part end
        else
            for _, part in ipairs(left) do parts[#parts + 1] = part end
            for _, part in ipairs(right) do parts[#parts + 1] = part end
        end
    else
        parts = splitSegment(text)
    end

    local normal, numericSuffix = {}, {}
    for _, part in ipairs(parts) do
        local kept = {}
        for token in part:gmatch("%S+") do
            local value = numericValue(token)
            if value and value > 13 then
                numericSuffix[#numericSuffix + 1] = token
            else
                kept[#kept + 1] = token
            end
        end
        if #kept > 0 then normal[#normal + 1] = table.concat(kept, " ") end
    end
    for _, token in ipairs(numericSuffix) do normal[#normal + 1] = token end
    return normal
end

local function prepare(input)
    local text = string.lower(tostring(input or ""))
    text = text:gsub("what's", "what is")
    text = text:gsub("what’s", "what is")

    text = wordReplace(text, "favourite", "favorite")
    text = wordReplace(text, "fav", "favorite")
    text = wordReplace(text, "colour", "color")
    text = wordReplace(text, "whats", "what is")

    -- Preserve order hints before removing the liaison word "the".
    text = text:gsub("%f[%w]at%s+the%s+end%f[^%w]", "zzorderendzz")
    text = text:gsub("%f[%w]at%s+the%s+start%f[^%w]", "zzorderstartzz")

    text = removeWords(text, {"what is", "who is", "how many", "tell me"})
    text = removeWords(text, {"the", "a", "an", "of", "for"})
    text = ordinalDigits(text)

    text = text:gsub("zzorderendzz", "at the end"):gsub("zzorderstartzz", "at the start")

    local protected = {}
    for index, phrase in ipairs(PROTECTED_PHRASES) do
        local token = "zzprotected" .. tostring(index - 1) .. "zz"
        local replaced
        text, replaced = text:gsub(phrase, token)
        if replaced > 0 then
            protected[token] = phrase
        end
    end

    return text, protected
end

local function restoreProtected(text, protected)
    for token, phrase in pairs(protected) do text = text:gsub(token, phrase) end
    return text
end

function Normalizer.normalize(input)
    local text, protected = prepare(input)

    text = text:gsub("[^%w%s]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    local result = table.concat(splitParts(text), " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    return restoreProtected(result, protected)
end

function Normalizer.parts(input)
    local text, protected = prepare(input)
    text = text:gsub("[^%w%s]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    local result = splitParts(text)
    for index, part in ipairs(result) do result[index] = restoreProtected(part, protected) end
    return result
end

function Normalizer.variants(input)
    local base = Normalizer.normalize(input)
    local result, seen = {}, {}
    local function add(value)
        value = value:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
        if value ~= "" and not seen[value] then
            seen[value] = true
            result[#result + 1] = value
        end
    end

    add(base)
    local ordinal = base
    for digit, word in pairs(DIGIT_TO_ORDINAL) do
        ordinal = ordinal:gsub("%f[%w]" .. digit .. "%f[^%w]", word)
    end
    add(ordinal)
    return result
end

return Normalizer
