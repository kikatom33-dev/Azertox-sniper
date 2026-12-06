-- main.lua
-- One-line executor bootstrap for the public Azertox-sniper repository.
-- It loads the GUI/redeemer, remote riddle database, and local fallback corpus.

local OWNER = "kikatom33-dev"
local REPOSITORY = "Azertox-sniper"
local BRANCH = "main"
local RAW = string.format("https://raw.githubusercontent.com/%s/%s/%s/", OWNER, REPOSITORY, BRANCH)
local CDN = string.format("https://cdn.jsdelivr.net/gh/%s/%s@%s/db.json", OWNER, REPOSITORY, BRANCH)
local MIRROR = string.format("https://raw.githubusercontent.com/%s/%s/%s/db.json", OWNER, REPOSITORY, BRANCH)
local SCRIPT_REVISION = "context-hotpath-remote-inspect-5"

local environment = (type(getgenv) == "function" and getgenv()) or _G
if environment.AzertoxRiddleDB and environment.AzertoxRiddleDBRevision == SCRIPT_REVISION then
    return environment.AzertoxRiddleDB
end

local function fetch(file)
    local ok, body = pcall(function()
        return game:HttpGet(RAW .. file .. "?v=" .. SCRIPT_REVISION)
    end)
    assert(ok and type(body) == "string" and #body > 0, "Could not download " .. file)
    return body
end

local function loadRemote(file)
    local chunk, compileError = loadstring(fetch(file))
    assert(chunk, compileError or ("Could not compile " .. file))
    return chunk()
end

local function loadAzertoxRedeemer()
    local source = fetch("Azertox_Redeemer.lua")
    local marker = source:find("-- AZERTOX REDEEMER", 1, true)
    assert(marker, "Azertox extension boundary not found")

    -- Luau limits one chunk to 200 local registers. The published file has a
    -- base and an appended extension; compile them separately and bridge only
    -- the references the extension actually needs.
    local baseBridge = [[
_G.__AzertoxBaseBridge = {
    UI = UI,
    player = player,
    RunService = RunService,
    RiddleEngine = RiddleEngine,
    log = log,
}
]]
    local extensionPrelude = [[
local __base = rawget(_G, "__AzertoxBaseBridge") or {}
local UI = __base.UI
local player = __base.player
local RunService = __base.RunService
local RiddleEngine = __base.RiddleEngine
local log = __base.log
]]

    local baseChunk, baseError = loadstring(source:sub(1, marker - 1) .. baseBridge)
    assert(baseChunk, baseError or "Could not compile Azertox base")
    local baseOk, baseResult = pcall(baseChunk)
    assert(baseOk, baseResult or "Azertox base failed")

    local extensionChunk, extensionError = loadstring(extensionPrelude .. source:sub(marker))
    assert(extensionChunk, extensionError or "Could not compile Azertox extension")
    local extensionOk, extensionResult = pcall(extensionChunk)
    assert(extensionOk, extensionResult or "Azertox extension failed")

    return baseResult or extensionResult
end

environment.AzertoxRiddleNormalizer = loadRemote("RiddleNormalizer.lua")
local Loader = loadRemote("RiddleDbLoader.lua")

local database = Loader.new({
    primaryUrl = CDN,
    mirrorUrl = MIRROR,
    cachePath = "sab_riddle_db.json",
    loadRemoteOnBoot = true,
    refreshWhenCached = false,
    geminiApiKey = environment.AzertoxGeminiApiKey or environment.GEMINI_API_KEY,
    logger = function(message)
        print("[Azertox DB] " .. tostring(message))
    end,
})

local bootOk, bootResult = pcall(function()
    return database:boot()
end)
if not bootOk then
    warn("[Azertox DB] boot failed; fallback table remains available: " .. tostring(bootResult))
end

environment.AzertoxRiddleDB = database
environment.AzertoxRiddleDBRevision = SCRIPT_REVISION
local remoteLookup = function(question)
    return database:resolve(question)
end
environment.__AzertoxRemoteRiddleLookup = remoteLookup
_G.__AzertoxRemoteRiddleLookup = remoteLookup
environment.AzertoxResolveRiddle = remoteLookup
environment.AzertoxReloadRiddleDB = function()
    return database:reload()
end

local redeemer = loadAzertoxRedeemer()
environment.AzertoxRedeemer = redeemer or environment.AzertoxUI or _G.__AzertoxDB

local status = database:getStatus()
print(string.format("[Azertox] ready · db=%s · version=%s · GUI loaded", tostring(status.source), tostring(status.version)))
return environment.AzertoxRedeemer
