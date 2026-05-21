-- CCStorageSystem startup / auto-updater
-- Baked in at serve time by the Flask server:
local SERVER_URL = "__SERVER_URL__"
local COMPUTER_NAME = "__COMPUTER_NAME__"

local CONFIG_FILE = "storage.cfg"

-- CONFIG_DEFAULTS_START
local DEFAULTS = {
    serverUrl     = SERVER_URL,
    computerName  = COMPUTER_NAME,
    storageName   = "main",   -- rednet hostname (match pocket.cfg storageName)
    storageChests = {"left"}, -- list of peripheral names for storage chests
    outputChest   = "top",    -- buffer chest adjacent to the inventory manager
    invManager    = "",       -- Advanced Peripherals inventory manager name
    invManagerDir = "top",    -- which side of the inv manager the output chest is on
}
-- CONFIG_DEFAULTS_END

-- ── helpers ──────────────────────────────────────────────────────────────────

local function fetch(url, timeout)
    local ok, res = pcall(http.get, url, nil, true)
    if not ok or not res then return nil end
    local body = res.readAll()
    res.close()
    return body
end

local function writeFile(path, data)
    local f = fs.open(path, "w")
    f.write(data)
    f.close()
end

local function readFile(path)
    if not fs.exists(path) then return nil end
    local f = fs.open(path, "r")
    local data = f.readAll()
    f.close()
    return data
end

-- ── self-update ───────────────────────────────────────────────────────────────

local FILES_TO_SYNC = {
    { remote = "/startup.lua",  local_ = "startup.lua"  },
    { remote = "/cfgutil.lua",  local_ = "cfgutil.lua"  },
    { remote = "/storage.lua",  local_ = "storage.lua"  },
    { remote = "/icons.lua",    local_ = "icons.lua"    },
    { remote = "/ui.lua",       local_ = "ui.lua"       },
    { remote = "/main.lua",     local_ = "main.lua"     },
    { remote = "/deposit.lua",  local_ = "deposit.lua"  },
}

local rebooting = false
for _, entry in ipairs(FILES_TO_SYNC) do
    local body = fetch(SERVER_URL .. entry.remote)
    if body then
        local existing = readFile(entry.local_)
        if body ~= existing then
            print("[update] " .. entry.local_)
            writeFile(entry.local_, body)
            if entry.local_ == "startup.lua" then
                rebooting = true
            end
        end
    else
        print("[warn] could not fetch " .. entry.remote)
    end
end

if rebooting then
    print("[update] startup updated — rebooting...")
    os.reboot()
end

-- ── config merge ─────────────────────────────────────────────────────────────

local Cfg = require("cfgutil")

local cfg = {}
local raw = readFile(CONFIG_FILE)
if raw then
    cfg = textutils.unserialiseJSON(raw) or {}
end

local added = Cfg.deepMergeMissing(DEFAULTS, cfg)
if #added > 0 then
    print("[cfg] new keys: " .. table.concat(added, ", "))
    writeFile(CONFIG_FILE, Cfg.jsonPretty(cfg))
end

-- ── launch main program ───────────────────────────────────────────────────────

local prog = shell.resolveProgram("main")
if prog then
    local tabId = multishell.launch({}, prog)
    multishell.setTitle(tabId, "Storage")
else
    print("[error] main.lua not found — did the sync succeed?")
end

local depProg = shell.resolveProgram("deposit")
if depProg then
    local tabId = multishell.launch({}, depProg)
    multishell.setTitle(tabId, "Deposit")
end
