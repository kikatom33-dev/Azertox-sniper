-- main.lua
-- One-line executor bootstrap for the public Azertox-sniper repository.
-- It loads the GUI/redeemer, remote riddle database, and local fallback corpus.

local OWNER = "kikatom33-dev"
local REPOSITORY = "Azertox-sniper"
local BRANCH = "main"
local RAW = string.format("https://raw.githubusercontent.com/%s/%s/%s/", OWNER, REPOSITORY, BRANCH)
local CDN = string.format("https://cdn.jsdelivr.net/gh/%s/%s@%s/db.json", OWNER, REPOSITORY, BRANCH)

local environment = (type(getgenv) == "function" and getgenv()) or _G
if environment.AzertoxRiddleDB then
    return environment.AzertoxRiddleDB
end

local function fetch(file)
    local ok, body = pcall(function()
        return game:HttpGet(RAW .. file)
    end)
    assert(ok and type(body) == "string" and #body > 0, "Could not download " .. file)
    return body
end

local function loadRemote(file)
    local chunk, compileError = loadstring(fetch(file))
    assert(chunk, compileError or ("Could not compile " .. file))
    return chunk()
end

environment.AzertoxRiddleNormalizer = loadRemote("RiddleNormalizer.lua")
local Loader = loadRemote("RiddleDbLoader.lua")

local database = Loader.new({
    primaryUrl = CDN,
    cachePath = "sab_riddle_db.json",
    loadRemoteOnBoot = true,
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
local remoteLookup = function(question)
    return database:resolve(question)
end
environment.__AzertoxRemoteRiddleLookup = remoteLookup
_G.__AzertoxRemoteRiddleLookup = remoteLookup
environment.AzertoxResolveRiddle = remoteLookup
environment.AzertoxReloadRiddleDB = function()
    return database:reload()
end

local redeemer = loadRemote("Azertox_Redeemer.lua")
environment.AzertoxRedeemer = redeemer or environment.AzertoxUI or _G.__AzertoxDB

local status = database:getStatus()
print(string.format("[Azertox] ready · db=%s · version=%s · GUI loaded", tostring(status.source), tostring(status.version)))
return environment.AzertoxRedeemer
