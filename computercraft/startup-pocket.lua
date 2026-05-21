-- Combined pocket startup: CCMinimap (map) + CCStorageSystem (storage)
-- First install: wget http://<storage-server>:5051/startup-pocket.lua startup.lua
-- Every boot after that this file self-updates from the storage server, then
-- pulls minimap files from the minimap server and storage files from the
-- storage server, and launches both as separate multishell tabs.
local MINIMAP_SERVER = "http://67.171.24.200:5055"
local STORAGE_SERVER = "__SERVER_URL__"

-- ── helpers ───────────────────────────────────────────────────────────────────

local function readFile(p)
    if not fs.exists(p) then return nil end
    local f = fs.open(p, "r"); local s = f.readAll(); f.close(); return s
end

local function writeFile(p, s)
    local f = fs.open(p, "w"); f.write(s); f.close()
end

local function fetch(url)
    local ok, r = pcall(http.get, url)
    if not ok or not r then return nil end
    local body = r.readAll(); r.close(); return body
end

local function fetchJson(url)
    local body = fetch(url)
    if not body then return nil end
    local ok, t = pcall(textutils.unserialiseJSON, body)
    return ok and t or nil
end

local function sync(server, remote, localName)
    local body = fetch(server .. "/" .. remote)
    if not body then print("[warn] could not fetch " .. remote); return end
    if readFile(localName) ~= body then
        writeFile(localName, body)
        print("[update] " .. localName)
    end
end

-- ── 1. self-update ────────────────────────────────────────────────────────────

local self_body = fetch(STORAGE_SERVER .. "/startup-pocket.lua")
if self_body and self_body ~= readFile("startup.lua") then
    writeFile("startup.lua", self_body)
    print("[update] startup.lua — rebooting...")
    sleep(0.5)
    os.reboot()
end

-- ── 2. minimap pocket files ───────────────────────────────────────────────────

sync(MINIMAP_SERVER, "minimap-pocket.lua", "minimap-pocket.lua")
sync(MINIMAP_SERVER, "ship.lua",           "ship.lua")
sync(MINIMAP_SERVER, "cfgutil.lua",        "cfgutil.lua")
sync(MINIMAP_SERVER, "sha256.lua",         "sha256.lua")

-- Shim so `minimap <cmd>` works the same as on the ship computer
local shim = 'shell.run("ship", ...)\n'
if readFile("minimap.lua") ~= shim then writeFile("minimap.lua", shim) end

-- ── 3. minimap pocket config merge ───────────────────────────────────────────

local Cfg = dofile("cfgutil.lua")
local mmDefs = fetchJson(MINIMAP_SERVER .. "/config.defaults.pocket")
if type(mmDefs) == "table" then
    local raw = readFile("minimap-pocket.cfg")
    local cur = {}
    if raw then
        local ok, t = pcall(textutils.unserialiseJSON, raw)
        if ok and type(t) == "table" then cur = t end
    end
    local added = Cfg.deepMergeMissing(mmDefs, cur)
    if #added > 0 then print("[cfg] minimap new keys: " .. table.concat(added, ", ")) end
    local out = Cfg.jsonPretty(cur) .. "\n"
    if readFile("minimap-pocket.cfg") ~= out then writeFile("minimap-pocket.cfg", out) end
end

-- ── 4. storage pocket files ───────────────────────────────────────────────────

sync(STORAGE_SERVER, "pocket.lua",         "pocket.lua")
sync(STORAGE_SERVER, "pocket-deposit.lua", "pocket-deposit.lua")
sync(STORAGE_SERVER, "icons.lua",          "icons.lua")

-- Make sure pocket.cfg has the serverUrl so icons.lua can reach the server.
local pocketCfg = {}
if fs.exists("pocket.cfg") then
    local f = fs.open("pocket.cfg", "r"); local d = f.readAll(); f.close()
    local ok, t = pcall(textutils.unserialiseJSON, d)
    if ok and type(t) == "table" then pocketCfg = t end
end
if pocketCfg.serverUrl ~= STORAGE_SERVER or pocketCfg.storageName == nil then
    pocketCfg.serverUrl   = STORAGE_SERVER
    pocketCfg.storageName = pocketCfg.storageName or "main"
    local out = Cfg.jsonPretty(pocketCfg) .. "\n"
    writeFile("pocket.cfg", out)
end

-- ── 5. launch all tabs ────────────────────────────────────────────────────────

local mmProg = shell.resolveProgram("minimap-pocket")
if mmProg then
    local id = multishell.launch({}, mmProg)
    multishell.setTitle(id, "Map")
else
    print("[error] minimap-pocket.lua not found")
end

local stProg = shell.resolveProgram("pocket")
if stProg then
    local id = multishell.launch({}, stProg)
    multishell.setTitle(id, "Storage")
else
    print("[error] pocket.lua not found")
end

local depProg = shell.resolveProgram("pocket-deposit")
if depProg then
    local id = multishell.launch({}, depProg)
    multishell.setTitle(id, "Deposit")
else
    print("[error] pocket-deposit.lua not found")
end
